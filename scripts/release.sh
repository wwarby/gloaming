#!/bin/zsh
# Builds, signs, notarises and publishes a release on GitHub, entirely on this Mac.
#
# Run it from a clean, up-to-date checkout of main after bumping
# MARKETING_VERSION in project.yml (year.month.n). It uploads Gloaming.dmg,
# which the README and website link to as releases/latest/download/Gloaming.dmg.
#
# The app, its watchdog helper and the DMG are signed with the Developer ID
# certificate in the login Keychain and notarised by Apple, so they open
# without a Gatekeeper warning. Notarisation uses the App Store Connect API
# key in private_keys/ (git ignores that folder; same key as Spectra Space).
#
# Usage: scripts/release.sh ["What changed"]
#        scripts/release.sh --build-only     sign + notarise into scratch/release, no publish
set -euo pipefail
cd ${0:A:h:h}
REPO=wwarby/gloaming
TEAM=57KPKGV2SY
SIGNING_IDENTITY="Developer ID Application: William Warby ($TEAM)"
API_KEY_ID=H4THVVDRTA
API_ISSUER=69a6de6e-53e0-47e3-e053-5b8c7c11a4d1
API_KEY_PATH="$PWD/private_keys/AuthKey_$API_KEY_ID.p8"
VERSION=$(sed -nE 's/^ *MARKETING_VERSION: *"?([0-9.]+)"?.*/\1/p' project.yml | head -1)
TAG="v$VERSION"
BUILD_ONLY=0
NOTES=""
if [[ ${1:-} == --build-only ]]; then BUILD_ONLY=1; else NOTES=${1:-}; fi
OUT=$PWD/scratch/release

step() { print "\n==> $*" }
notarise() {  # file
  xcrun notarytool submit $1 --key $API_KEY_PATH --key-id $API_KEY_ID --issuer $API_ISSUER --wait \
    | tee $OUT/notary.log
  grep -q "status: Accepted" $OUT/notary.log
}

step "Preflight ($VERSION)"
[[ $VERSION =~ '^[0-9]{4}\.[0-9]{1,2}\.[0-9]+$' ]] || { echo "MARKETING_VERSION '$VERSION' isn't year.month.n" >&2; exit 1; }
if [[ $BUILD_ONLY == 0 ]]; then
  [[ -z $(git status --porcelain) ]] || { echo "Commit or stash your changes first." >&2; exit 1; }
  git fetch -q origin main
  [[ $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] \
    || { echo "Check out main and pull, so the release is built from what's on GitHub." >&2; exit 1; }
  if gh release view $TAG --repo $REPO >/dev/null 2>&1; then
    echo "$TAG is already released. Bump MARKETING_VERSION in project.yml first." >&2; exit 1
  fi
fi
security find-identity -v -p codesigning | grep -q "$SIGNING_IDENTITY" \
  || { echo "The certificate \"$SIGNING_IDENTITY\" isn't in the Keychain." >&2; exit 1; }
[[ -f $API_KEY_PATH ]] || { echo "The notarisation key $API_KEY_PATH is missing." >&2; exit 1; }
FREE_GB=$(df -g /System/Volumes/Data | awk 'NR == 2 {print $4}')
(( FREE_GB >= 30 )) || { echo "Only ${FREE_GB} GB free; stopping (needs 30)." >&2; exit 1; }

# Fresh output folder each run; scripts/clean.sh removes it afterwards.
[[ -e $OUT ]] && { echo "$OUT exists from an earlier run; run scripts/clean.sh --apply first." >&2; exit 1; }
mkdir -p $OUT
BUILD=$(git rev-list --count HEAD)

step "Unit tests"
(cd Core && swift test --scratch-path $PWD/../scratch/core-build)

step "Archive $VERSION ($BUILD)"
xcodegen generate --quiet
xcodebuild -project Gloaming.xcodeproj -scheme Gloaming -configuration Release \
  -derivedDataPath scratch/DerivedData -archivePath $OUT/Gloaming.xcarchive \
  CURRENT_PROJECT_VERSION=$BUILD archive -quiet

step "Export with Developer ID"
cat > $OUT/ExportOptions.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath $OUT/Gloaming.xcarchive -exportPath $OUT/export \
  -exportOptionsPlist $OUT/ExportOptions.plist -quiet
APP=$OUT/export/Gloaming.app
codesign --verify --deep --strict --verbose=2 $APP
for bin in $APP/Contents/MacOS/Gloaming $APP/Contents/MacOS/gloaming-watchdog; do
  info=$(codesign -dv $bin 2>&1)
  [[ $info == *'(runtime)'* ]] || { echo "hardened runtime missing on $bin" >&2; exit 1; }
done

step "Notarise and staple the app"
ditto -c -k --keepParent $APP $OUT/Gloaming-app.zip
notarise $OUT/Gloaming-app.zip
xcrun stapler staple $APP

step "Build, sign, notarise and staple the DMG"
mkdir -p $OUT/dmg
ditto $APP $OUT/dmg/Gloaming.app
ln -s /Applications $OUT/dmg/Applications
hdiutil create -volname Gloaming -srcfolder $OUT/dmg -fs HFS+ -format UDZO -ov $OUT/Gloaming.dmg -quiet
codesign --force --timestamp --sign "$SIGNING_IDENTITY" $OUT/Gloaming.dmg
notarise $OUT/Gloaming.dmg
xcrun stapler staple $OUT/Gloaming.dmg
spctl --assess --type execute --verbose $APP
spctl --assess --type open --context context:primary-signature --verbose $OUT/Gloaming.dmg

if [[ $BUILD_ONLY == 1 ]]; then
  print "\nBuilt $OUT/Gloaming.dmg (not published)"
  exit 0
fi

step "Publish $TAG"
if [[ -n $NOTES ]]; then NOTE_ARGS=(--notes "$NOTES"); else NOTE_ARGS=(--generate-notes); fi
gh release create $TAG --repo $REPO --target $(git rev-parse HEAD) \
  --title "Gloaming $VERSION" $NOTE_ARGS $OUT/Gloaming.dmg
print "\nReleased $TAG: https://github.com/$REPO/releases/tag/$TAG"
