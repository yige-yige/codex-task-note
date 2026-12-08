#!/bin/zsh
set -eu
cd "${0:A:h}"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
name="Codex 便利贴.app"
if [[ ${RESUME_TRIAL:-0} == 1 ]]; then name="任务便利贴·接着上次.app"; fi
bundle="$stage/$name"
out=${BUILD_DIR:-"$PWD/build"}
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$out"
xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$bundle/Contents/MacOS/CodexNote"
cp Info.plist "$bundle/Contents/Info.plist"

if [[ ${RESUME_TRIAL:-0} == 1 ]]; then
    if [[ -n ${TRIAL_INVITATION_FILE:-} ]]; then
        python3 - "$TRIAL_INVITATION_FILE" "$bundle/Contents/Resources/TrialAccess.json" <<'PYINVITE'
import json, re, sys
from urllib.parse import urlsplit
invite=json.load(open(sys.argv[1]))
url=urlsplit(invite["endpoint"])
if (set(invite)!={"endpoint","identity"} or not url.hostname or url.username or url.password
    or url.path not in ("","/") or url.query or url.fragment
    or not (url.scheme=="https" or (url.scheme=="http" and url.hostname=="127.0.0.1"))
    or not re.fullmatch(r"[A-Za-z0-9_-]{43}",invite["identity"])):
    sys.exit("Invalid pilot invitation")
with open(sys.argv[2],"w") as f: json.dump(invite,f)
PYINVITE
    fi
    if [[ ${PILOT_DISTRIBUTION:-0} == 1 && ${DEVELOPER_ID_APPLICATION:-} != "Developer ID Application:"* ]]; then
        echo "邀请分发需配置 Developer ID Application 签名身份" >&2
        exit 1
    fi
    /usr/libexec/PlistBuddy -c 'Set CFBundleIdentifier local.codexnote.resume-trial' "$bundle/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Set CFBundleDisplayName 任务便利贴·接着上次' "$bundle/Contents/Info.plist"
fi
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
ditto --norsrc --noextattr "$bundle" "$out/$name"
codesign --verify --strict "$out/$name"
echo "$out/$name"
