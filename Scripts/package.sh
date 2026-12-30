#!/bin/bash
set -euo pipefail

version=""
build_number="${BUILD_NUMBER:-}"
arch="${ARCH:-universal}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            [[ $# -ge 2 ]] || { echo "Missing value for --version" >&2; exit 1; }
            version="${2#v}"
            shift 2
            ;;
        --build-number)
            [[ $# -ge 2 ]] || { echo "Missing value for --build-number" >&2; exit 1; }
            build_number="$2"
            shift 2
            ;;
        --arch)
            [[ $# -ge 2 ]] || { echo "Missing value for --arch" >&2; exit 1; }
            arch="$2"
            shift 2
            ;;
        *)
            echo "Usage: $0 [--version <semver>] [--build-number <n>] [--arch <universal|arm64|x86_64>]" >&2
            exit 1
            ;;
    esac
done

cd -P "$(dirname "$0")/.."
app="$PWD/QuietSnow.app"
work="$PWD/tmp/package"
[[ ! -L tmp && ! -L "$work" ]] || exit 1
mkdir -p "$work"
export TMPDIR="$work/"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home"
export CLANG_MODULE_CACHE_PATH="$work/modules" SWIFTPM_MODULECACHE_OVERRIDE="$work/modules"
mkdir -p "$HOME" "$CLANG_MODULE_CACHE_PATH"

# Serialize builds and keep the previous bundle until its replacement verifies.
stage="$work/stage"
mkdir "$stage" || { echo "Check for an existing package job in $stage" >&2; exit 1; }
cleanup() {
    if [[ -d "$stage/previous.app" && ! -e "$app" && ! -L "$app" ]]; then
        mv "$stage/previous.app" "$app" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

plist=Resources/Info.plist
plutil -lint "$plist"
if [[ -e "$app" || -L "$app" ]]; then
    if [[ -L "$app" || ! -d "$app" ]] ||
       [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != "$(plutil -extract CFBundleIdentifier raw "$plist")" ]]; then
        echo "Refusing to replace an unrelated path at $app" >&2
        exit 1
    fi
fi

# Only the local, dependency-free manifest runs inside the host sandbox.
arch_flags=()
case "$arch" in
    universal) arch_flags=(--arch arm64 --arch x86_64) ;;
    arm64)     arch_flags=(--arch arm64) ;;
    x86_64)    arch_flags=(--arch x86_64) ;;
    *)
        echo "Unsupported --arch: $arch (expected universal, arm64, or x86_64)" >&2
        exit 1
        ;;
esac
build=(swift build -c release -j 1 -debug-info-format none --product QuietSnow --disable-sandbox
       "${arch_flags[@]}"
       --scratch-path "$work/build"
       --cache-path "$work/cache" --config-path "$work/config" --security-path "$work/security"
       --manifest-cache none)
"${build[@]}"
bin=$("${build[@]}" --show-bin-path)
bundle="$stage/QuietSnow.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$plist" "$bundle/Contents/Info.plist"
if [[ -n "$version" ]]; then
    plutil -replace CFBundleShortVersionString -string "$version" "$bundle/Contents/Info.plist"
fi
if [[ -n "$build_number" ]]; then
    plutil -replace CFBundleVersion -string "$build_number" "$bundle/Contents/Info.plist"
fi
plutil -lint "$bundle/Contents/Info.plist" >/dev/null
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
fi
if [[ -d Resources/Pets ]]; then
    cp -R Resources/Pets "$bundle/Contents/Resources/Pets"
fi
install -m 755 "$bin/QuietSnow" "$bundle/Contents/MacOS/QuietSnow"
lipo -archs "$bundle/Contents/MacOS/QuietSnow"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --verbose "$bundle"

if [[ -d "$app" ]]; then
    mv "$app" "$stage/previous.app"
fi
mv "$bundle" "$app"
echo "$app"
