#!/bin/zsh
# Builds "iPhone Launcher.app" in this folder.
set -e
cd "$(dirname "$0")"
swift build -c release
APP="iPhone Launcher.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Launcher "$APP/Contents/MacOS/Launcher"
strip -S -x "$APP/Contents/MacOS/Launcher"   # removes debug info (it contains local build paths)
cp -R Stub "$APP/Contents/Resources/Stub"

# Icon
TMP=$(mktemp -d)
swift tools/MakeIcon.swift "$TMP/icon.png"
mkdir "$TMP/AppIcon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$TMP"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>iPhone Launcher</string>
  <key>CFBundleDisplayName</key><string>iPhone Launcher</string>
  <key>CFBundleIdentifier</key><string>local.iphonelauncher</string>
  <key>CFBundleExecutable</key><string>Launcher</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Signed with your Apple Development certificate (ad-hoc otherwise): macOS keeps permissions (Accessibility) across rebuilds
IDENT=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
[ -n "$ADHOC" ] && IDENT=""   # ADHOC=1 ./build.sh → ad-hoc signature (used for public releases)
codesign -f -s "${IDENT:--}" --deep "$APP"
echo "✅ $APP ready."
