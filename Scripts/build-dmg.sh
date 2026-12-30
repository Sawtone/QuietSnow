#!/bin/bash
set -euo pipefail

version_tag=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            [[ $# -ge 2 ]] || { echo "Missing value for --version" >&2; exit 1; }
            version_tag="$2"
            shift 2
            ;;
        *)
            echo "Usage: $0 [--version <tag>]" >&2
            exit 1
            ;;
    esac
done

cd -P "$(dirname "$0")/.."
if [[ -n "$version_tag" ]]; then
    ./Scripts/package.sh --version "$version_tag"
    dmg="$PWD/QuietSnow-${version_tag}.dmg"
else
    ./Scripts/package.sh
    dmg="$PWD/QuietSnow.dmg"
fi

stage="$PWD/tmp/dmg-stage"
rm -rf "$stage" "$dmg"
mkdir -p "$stage"
cp -R "$PWD/QuietSnow.app" "$stage/QuietSnow.app"
ln -s /Applications "$stage/Applications"

hdiutil create -volname "QuietSnow" -srcfolder "$stage" -ov -format UDZO "$dmg"
rm -rf "$stage"
echo "$dmg"
