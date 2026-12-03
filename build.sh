#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/work-71"
OUT="$HERE/output"
[[ $(uname -s) == Darwin ]] || { echo 'macOS with Xcode is required.'; exit 1; }
command -v xcodegen >/dev/null || { echo 'Install XcodeGen: brew install xcodegen'; exit 1; }
SDK=$(xcrun --sdk iphoneos --show-sdk-version)
[[ ${SDK%%.*} -ge 26 ]] || { echo "Select Xcode 26+ (current iOS SDK: $SDK)."; exit 1; }
[[ ! -e "$ROOT" ]] || { echo "Move or remove $ROOT before rebuilding (keeps edits safe)."; exit 1; }
git clone --depth 1 --branch v1.0.0-71 https://github.com/Ventspew/openoriel.git "$ROOT"
python3 "$HERE/prepare.py" "$ROOT"
cd "$ROOT"
xcodegen generate
mkdir -p "$OUT"
xcodebuild -project Oriel.xcodeproj -scheme Oriel -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$ROOT/DerivedData" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build 2>&1 | tee "$OUT/build.log"
APP="$ROOT/DerivedData/Build/Products/Release-iphoneos/Oriel.app"
python3 - "$APP" <<'PY'
import pathlib,plistlib,sys
app=pathlib.Path(sys.argv[1]); p=plistlib.loads((app/'Info.plist').read_bytes())
assert 2 in p['UIDeviceFamily'], 'iPad device family missing'
assert p.get('UILaunchStoryboardName')=='LaunchScreen', 'Launch storyboard not declared'
assert list(app.rglob('LaunchScreen.storyboardc')), 'Compiled launch storyboard missing'
assert (app/'ar.lproj/Localizable.strings').is_file(), 'Arabic localization missing'
assert not p.get('UILaunchScreen',{}), 'Unexpected generated launch screen'
print('Bundle checks passed: iPad + launch storyboard + Arabic resources.')
PY
xcrun vtool -show-build "$APP/Oriel" | tee "$OUT/sdk.txt"
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Payload"; ditto "$APP" "$STAGE/Payload/Oriel.app"
IPA="$OUT/Oriel-71-iPad-Arabic-unsigned.ipa"
ditto -c -k --keepParent "$STAGE/Payload" "$IPA"
unzip -tq "$IPA"
echo "Unsigned IPA: $IPA"
