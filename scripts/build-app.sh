#!/bin/zsh
# Builds Raskladka.app into build/.
#   --universal   one binary for Apple silicon and Intel (what release.sh uses)
#   --install     copy it to ~/Applications and restart it
# Signing, first that applies:
#   RASKLADKA_SIGN_ID   a "Developer ID Application: …" identity (hardened runtime,
#                       timestamp): no Gatekeeper warning once notarized.
#   "Raskladka Local Signing" in the keychain (scripts/make-signing-cert.sh):
#                       same identity on every build, so Accessibility stays allowed.
#   ad hoc              every build is a new identity to macOS; Accessibility
#                       must be removed and allowed again after each one.
set -euo pipefail
cd "${0:A:h}/.."

universal=0; install=0
for a in "$@"; do
  case $a in
    --universal) universal=1 ;;
    --install) install=1 ;;
    *) echo "unknown option $a" >&2; exit 2 ;;
  esac
done

VERSION=$(<VERSION)
# The public history starts from one commit; 16 builds came before it.
BUILD=$(( 16 + $(git rev-list --count HEAD 2>/dev/null || echo 1) ))
BUNDLE_ID=${RASKLADKA_BUNDLE_ID:-local.raskladka}
APP=build/Raskladka.app

if (( universal )); then
  # Ask SwiftPM where each build lands: Swift 6.4 puts both architectures in
  # one .build/out folder, so take each binary right after its build.
  mkdir -p build
  for arch in arm64 x86_64; do
    out="$(swift build -c release --triple $arch-apple-macosx14.0 --show-bin-path)/Raskladka"
    rm -f "$out"      # a build that writes elsewhere must fail, not ship the old file
    swift build -c release --triple $arch-apple-macosx14.0
    [[ "$(lipo -archs "$out")" == "$arch" ]] || { echo "build for $arch gave $(lipo -archs "$out")" >&2; exit 1; }
    cp "$out" "build/Raskladka-$arch"
  done
  BIN=build/Raskladka-universal
  lipo -create -output $BIN build/Raskladka-arm64 build/Raskladka-x86_64
else
  BIN="$(swift build -c release --show-bin-path)/Raskladka"
  rm -f "$BIN"
  swift build -c release
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Raskladka"
# Debug records hold this Mac's folder names, the user's name included: not for sharing.
strip -S -x "$APP/Contents/MacOS/Raskladka"
if grep -qaF "$HOME/" "$APP/Contents/MacOS/Raskladka"; then
  echo "the app still contains paths from $HOME" >&2; exit 1
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>Raskladka</string>
  <key>CFBundleDisplayName</key><string>Raskladka</string>
  <key>CFBundleExecutable</key><string>Raskladka</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHumanReadableCopyright</key><string>MIT licence</string>
</dict>
</plist>
PLIST

LOCAL_ID="Raskladka Local Signing"
if [[ -n "${RASKLADKA_SIGN_ID:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$RASKLADKA_SIGN_ID" "$APP"
  SIGNED="Developer ID"
elif security find-certificate -c "$LOCAL_ID" >/dev/null 2>&1; then
  codesign --force --options runtime --sign "$LOCAL_ID" "$APP"
  SIGNED="$LOCAL_ID"
else
  echo "warning: signing ad hoc; run scripts/make-signing-cert.sh to keep Accessibility across builds" >&2
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
  SIGNED="ad hoc"
fi
codesign --verify --strict "$APP"
echo "Built $APP $VERSION ($BUILD), $(lipo -archs "$APP/Contents/MacOS/Raskladka"), signed: $SIGNED"

if (( install )); then
  mkdir -p ~/Applications
  pkill -x Raskladka 2>/dev/null || true
  rm -rf ~/Applications/Raskladka.app
  cp -R "$APP" ~/Applications/
  open ~/Applications/Raskladka.app
  echo "Installed and started ~/Applications/Raskladka.app"
fi
