#!/bin/zsh
set -eu
cd "${0:A:h}"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Codex 便利贴.app"
mkdir -p "$bundle/Contents/MacOS" build
xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$bundle/Contents/MacOS/CodexNote"
cp Info.plist "$bundle/Contents/Info.plist"
xattr -cr "$bundle"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
ditto --norsrc --noextattr "$bundle" 'build/Codex 便利贴.app'
echo "$PWD/build/Codex 便利贴.app"
