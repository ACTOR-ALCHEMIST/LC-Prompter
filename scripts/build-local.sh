#!/bin/bash
# Apple silicon build for Macs with Command Line Tools only.
set -euo pipefail
cd "$(dirname "$0")/.."

optimization=-Onone
if [[ $# == 1 && $1 == --release ]]; then
    optimization=-O
elif [[ $# != 0 ]]; then
    echo "Usage: $0 [--release]" >&2
    exit 2
fi

release_setting() {
    plutil -extract "objects.2BA14C4630AEDBC20031CEBC.buildSettings.$1" raw -o - AiTerminal.xcodeproj/project.pbxproj
}

name=$(release_setting 'PRODUCT_NAME[sdk=macosx*]')
minimum=$(release_setting MACOSX_DEPLOYMENT_TARGET)
mkdir -p build/Local
work=$(mktemp -d build/Local/tmp.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
app="$work/$name.app"
mkdir -p "$app/Contents/MacOS"
swiftc -swift-version 5 -target "arm64-apple-macosx$minimum" -default-isolation MainActor \
    -enable-upcoming-feature MemberImportVisibility -enable-upcoming-feature NonisolatedNonsendingByDefault \
    "$optimization" -whole-module-optimization -module-name LC_Prompter AiTerminal/*.swift -o "$app/Contents/MacOS/$name"

plist="$app/Contents/Info.plist"
cp AiTerminal-Info.plist "$plist"
plutil -insert CFBundleExecutable -string "$name" "$plist"
plutil -insert CFBundleName -string "$name" "$plist"
plutil -insert CFBundleIdentifier -string "$(release_setting 'PRODUCT_BUNDLE_IDENTIFIER[sdk=macosx*]')" "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleVersion -string "$(release_setting CURRENT_PROJECT_VERSION)" "$plist"
plutil -insert CFBundleShortVersionString -string "$(release_setting MARKETING_VERSION)" "$plist"
plutil -insert LSMinimumSystemVersion -string "$minimum" "$plist"
plutil -insert LSUIElement -bool true "$plist"
plutil -insert NSPrincipalClass -string NSApplication "$plist"

cp AiTerminal.entitlements "$work/local.entitlements"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.app-sandbox bool true' "$work/local.entitlements"
codesign --force --sign - --entitlements "$work/local.entitlements" "$app"
codesign --verify --deep --strict "$app"
if [[ -d "build/Local/$name.app" ]]; then mv "build/Local/$name.app" "$work/previous.app"; fi
mv "$app" build/Local/
echo "$PWD/build/Local/$name.app"
