#!/bin/bash
set -euo pipefail

cd -P "$(dirname "$0")/.."
./Scripts/package.sh

dmg="$PWD/QuietSnow.dmg"
stage="$PWD/tmp/dmg-stage"
rm -rf "$stage" "$dmg"
mkdir -p "$stage"
cp -R "$PWD/QuietSnow.app" "$stage/QuietSnow.app"
ln -s /Applications "$stage/Applications"

hdiutil create -volname "QuietSnow" -srcfolder "$stage" -ov -format UDZO "$dmg"
rm -rf "$stage"
echo "$dmg"
