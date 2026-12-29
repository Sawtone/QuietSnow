#!/bin/bash
set -euo pipefail

cd -P "$(dirname "$0")/.."
work="$PWD/tmp/lab"
[[ ! -L tmp && ! -L "$work" ]] || exit 1
export TMPDIR="$work/tmp/" HOME="$work/home" CFFIXED_USER_HOME="$work/home"
export CLANG_MODULE_CACHE_PATH="$work/modules" SWIFTPM_MODULECACHE_OVERRIDE="$work/modules"
mkdir -p "$TMPDIR" "$HOME" "$CLANG_MODULE_CACHE_PATH"

build=(swift build -c release -j 1 -debug-info-format none --product SnowLab --disable-sandbox
       --scratch-path "$work/build" --cache-path "$work/cache" --config-path "$work/config"
       --security-path "$work/security" --manifest-cache none)
"${build[@]}"
bin=$("${build[@]}" --show-bin-path)
case "${1:-}" in
    demo|shot|benchmark|--help) ;;
    *) set -- demo "$@" ;;
esac
exec "$bin/SnowLab" "$@"
