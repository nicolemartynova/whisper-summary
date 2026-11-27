#!/bin/bash
# Run inside the FULL source package, with App/Vendor present. Requires Xcode + Python 3.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUTPUT=${1:-"$ROOT/dist"}
mkdir -p "$OUTPUT"
OUTPUT=$(cd "$OUTPUT" && pwd)
WORK=$(mktemp -d /tmp/whisper-summary-dmg.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
python3 - "$ROOT" "$WORK/source" <<'PY'
from pathlib import Path
import shutil,sys
src,dst=map(Path,sys.argv[1:])
for name in ('App','scripts'):
    shutil.copytree(src/name,dst/name,copy_function=shutil.copyfile,symlinks=True,ignore=shutil.ignore_patterns('xcuserdata','__pycache__'))
PY
python3 "$WORK/source/scripts/configure.py" --bundle org.whispersummary.mac --local-only
xcodebuild -project "$WORK/source/App/WhisperSummary.xcodeproj" \
  -scheme WhisperSummaryMac -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$WORK/DerivedData" CODE_SIGNING_ALLOWED=NO \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO MARKETING_VERSION=0.1.1 CURRENT_PROJECT_VERSION=2 build
mkdir "$WORK/image"
python3 - "$WORK/DerivedData/Build/Products/Release/Whisper Summary.app" "$WORK/image/Whisper Summary.app" <<'PY'
import shutil,sys,plistlib
from pathlib import Path
shutil.copytree(sys.argv[1],sys.argv[2],copy_function=shutil.copyfile,symlinks=True)
p=Path(sys.argv[2])/"Contents/Info.plist"
d=plistlib.loads(p.read_bytes());d["CFBundleShortVersionString"]="0.1.1";d["CFBundleVersion"]="2"
p.write_bytes(plistlib.dumps(d))
PY
APP="$WORK/image/Whisper Summary.app"
# copyfile intentionally omits metadata; restore required executable permissions.
chmod +x "$APP/Contents/MacOS/Whisper Summary" "$APP/Contents/Frameworks/whisper.framework/Versions/A/whisper"
codesign --force --sign - "$APP/Contents/Frameworks/whisper.framework"
codesign --force --sign - --entitlements "$WORK/source/App/Mac.entitlements" "$APP"
codesign --verify --deep --strict "$APP"
ln -s /Applications "$WORK/image/Applications"
cp "$ROOT/docs/MAC-DMG.md" "$WORK/image/READ-ME.md"
hdiutil create -volname 'Whisper Summary' -srcfolder "$WORK/image" -format UDZO -ov \
  "$OUTPUT/WhisperSummary-0.1.1-macOS-universal.dmg"
hdiutil verify "$OUTPUT/WhisperSummary-0.1.1-macOS-universal.dmg"
(cd "$OUTPUT" && shasum -a 256 WhisperSummary-0.1.1-macOS-universal.dmg > WhisperSummary-0.1.1-macOS-universal.dmg.sha256)
echo 'DMG uses ad-hoc signing, is NOT Apple-notarized, and has no iCloud synchronization.'
