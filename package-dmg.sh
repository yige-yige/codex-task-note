#!/bin/zsh
set -eu
cd "${0:A:h}"
if [[ $(uname -m) != arm64 ]]; then
    echo '请在 Apple Silicon Mac 上构建此发行包。' >&2
    exit 1
fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
BUILD_DIR="$stage/build" ./build.sh
payload="$stage/payload"
app="$payload/任务便利贴.app"
mkdir -p "$payload" build
mv "$stage/build/Codex 便利贴.app" "$app"
ln -s /Applications "$payload/Applications"
[[ $(lipo -archs "$app/Contents/MacOS/CodexNote") == arm64 ]]
codesign --verify --strict "$app"
dmg="$stage/CodexTaskNote-macOS.dmg"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "任务便利贴 $version" -srcfolder "$payload" "$dmg"
if [[ -n ${DEVELOPER_ID_APPLICATION:-} ]]; then
    codesign --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$dmg"
    if [[ -n ${NOTARY_PROFILE:-} ]]; then
        xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$dmg"
        xcrun stapler validate "$dmg"
    fi
fi
hdiutil verify -quiet "$dmg"
mv -f "$dmg" build/CodexTaskNote-macOS.dmg
shasum -a 256 build/CodexTaskNote-macOS.dmg
