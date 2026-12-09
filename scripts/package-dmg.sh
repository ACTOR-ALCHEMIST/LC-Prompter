#!/bin/bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 '/path/to/LC Prompter.app' '/path/to/release.dmg'" >&2
    exit 2
fi

app=$1
output=$2
if [[ ! -d "$app" || "$output" != *.dmg || -e "$output" ]]; then
    echo "Choose an existing app bundle and a new .dmg output path." >&2
    exit 1
fi

bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")
if [[ "$bundle_id" != cc.jasperhu.LCPrompter ]]; then
    echo "The app's bundle identifier must be cc.jasperhu.LCPrompter." >&2
    exit 1
fi
codesign --verify --deep --strict "$app"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
script_dir=$(cd "$(dirname "$0")" && pwd)
ditto "$app" "$stage/LC Prompter.app"
codesign --verify --deep --strict "$stage/LC Prompter.app"
cp "$script_dir/../LICENSE" "$stage/LICENSE.txt"
ln -s /Applications "$stage/Applications"
hdiutil create -format UDZO -fs HFS+ -volname 'LC Prompter' -srcfolder "$stage" "$output"
hdiutil verify "$output"
