#!/bin/zsh
# Makes dist/Raskladka-<version>.dmg to share: universal app, Applications
# shortcut, install guide. Runs the tests first.
#
# For a build colleagues can open without a Gatekeeper warning (needs an Apple
# Developer account, e.g. the company's):
#   RASKLADKA_SIGN_ID="Developer ID Application: Company (TEAMID)" \
#   RASKLADKA_NOTARY_PROFILE=raskladka ./scripts/release.sh
# where the profile was saved once with
#   xcrun notarytool store-credentials raskladka --apple-id … --team-id … --password <app-specific>
set -euo pipefail
cd "${0:A:h}/.."

VERSION=$(<VERSION)
if [[ -n "$(git status --porcelain)" ]]; then
  echo "warning: uncommitted changes go into this build" >&2
fi

./scripts/test.sh > build-test.log 2>&1 || { cat build-test.log; echo "tests failed" >&2; exit 1; }
grep -E 'Test run' build-test.log; rm -f build-test.log

./scripts/build-app.sh --universal
# Real layouts and dictionary: both languages must be set up on this Mac.
build/Raskladka.app/Contents/MacOS/Raskladka --selftest > build/selftest.log \
  || { cat build/selftest.log; echo "self-test failed" >&2; exit 1; }
tail -1 build/selftest.log

STAGE=build/dmg
DMG=dist/Raskladka-$VERSION.dmg
rm -rf $STAGE && mkdir -p $STAGE dist
cp -R build/Raskladka.app $STAGE/
ln -s /Applications $STAGE/Applications
cp docs/INSTALL.md "$STAGE/How to install.md"
rm -f $DMG
hdiutil create -quiet -volname "Raskladka $VERSION" -srcfolder $STAGE -format UDZO -fs HFS+ $DMG

if [[ -n "${RASKLADKA_SIGN_ID:-}" ]]; then
  codesign --force --timestamp --sign "$RASKLADKA_SIGN_ID" $DMG
  if [[ -n "${RASKLADKA_NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit $DMG --keychain-profile "$RASKLADKA_NOTARY_PROFILE" --wait
    xcrun stapler staple $DMG
  fi
  spctl --assess --type open --context context:primary-signature -v $DMG || true
  KIND="signed with $RASKLADKA_SIGN_ID${RASKLADKA_NOTARY_PROFILE:+, notarized}"
elif codesign -d -r- build/Raskladka.app 2>&1 | grep -q 'certificate leaf'; then
  KIND="signed with Raskladka Local Signing: colleagues do Open Anyway and re-allow Accessibility after each update"
else
  KIND="ad-hoc signed: Open Anyway once, and Accessibility re-allowed after every update"
fi

hdiutil verify -quiet $DMG
(cd dist && shasum -a 256 ${DMG:t} > ${DMG:t}.sha256)
echo
echo "$DMG  ($(du -h $DMG | cut -f1), $KIND)"
cat $DMG.sha256
