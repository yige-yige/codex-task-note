#!/bin/zsh
set -eu
cd "${0:A:h}"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Codex 便利贴.app"
out=${BUILD_DIR:-"$PWD/build"}
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$out"
xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$bundle/Contents/MacOS/CodexNote"
cp Info.plist "$bundle/Contents/Info.plist"

icons="$stage/TaskNote.iconset"
mkdir "$icons"
sips -s format png Resources/TaskNote.svg --out "$stage/icon.png" >/dev/null
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$stage/icon.png" --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -z "$((2 * size))" "$((2 * size))" "$stage/icon.png" --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$bundle/Contents/Resources/TaskNote.icns"
if [[ -n ${DEVELOPER_ID_APPLICATION:-} ]]; then
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$bundle"
else
    codesign --force --sign - "$bundle"
fi
codesign --verify --strict "$bundle"
ditto "$bundle" "$out/Codex 便利贴.app"
codesign --verify --strict "$out/Codex 便利贴.app"
echo "$out/Codex 便利贴.app"
