#!/bin/bash
# Build "Vitrin Mirror.app" (cable + wireless AirPlay Screen Mirroring)
#   bash build.sh            -> build + sign (Developer ID) into ./Vitrin Mirror.app
#   bash build.sh release    -> also make + notarize + staple dist/VitrinMirror-<ver>.dmg
set -e
cd "$(dirname "$0")"
VER=${VER:-1.7}
NAME="Vitrin Mirror"
D=deps
A="$NAME.app"
SIGN="Developer ID Application: Amin Fardin (SR83Z77M8S)"
mkdir -p build dist
clang -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -c src/bz_airplay.c -I$D/UxPlay/lib -I$D/libplist/include -o build/bz_airplay.o
rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
# universal: Apple Silicon + Intel
for ARCH in arm64 x86_64; do
  swiftc -swift-version 5 -O -target $ARCH-apple-macos14.0 -import-objc-header src/bz_airplay.h src/main.swift src/License.swift src/Control.swift src/Update.swift build/bz_airplay.o \
    $D/universal/libairplay.a $D/universal/libplist.a $D/universal/libcrypto.a \
    -framework Cocoa -framework AVFoundation -framework CoreMediaIO -framework VideoToolbox -framework CoreImage -framework IOKit \
    -o build/VitrinMirror-$ARCH
done
lipo -create build/VitrinMirror-arm64 build/VitrinMirror-x86_64 -output "$A/Contents/MacOS/VitrinMirror"

# icon
"$A/Contents/MacOS/VitrinMirror" --export-icon build/icon1024.png
rm -rf build/AppIcon.iconset; mkdir build/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon1024.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon1024.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$A/Contents/Resources/AppIcon.icns"

cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>com.vitrinnetwork.mirror</string>
<key>CFBundleExecutable</key><string>VitrinMirror</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VER</string>
<key>CFBundleVersion</key><string>$VER</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHumanReadableCopyright</key><string>© 2026 Vitrin Network GmbH</string>
<key>NSCameraUsageDescription</key><string>Shows the screen of an iPhone connected with a cable.</string>
<key>NSLocalNetworkUsageDescription</key><string>Lets your iPhone find Vitrin Mirror in Screen Mirroring.</string>
<key>NSBonjourServices</key><array><string>_airplay._tcp</string><string>_raop._tcp</string></array>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.vitrinnetwork.mirror</string><key>CFBundleURLSchemes</key><array><string>vitrinmirror</string></array></dict></array>
</dict></plist>
P
cat > build/entitlements.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.device.camera</key><true/>
<key>com.apple.security.device.audio-input</key><false/>
</dict></plist>
P
codesign --force --options runtime --timestamp --entitlements build/entitlements.plist --sign "$SIGN" "$A"
codesign --verify --strict "$A"
echo "BUILD OK: $A"

[ "$1" = "release" ] || exit 0

# DMG installer (drag to Applications)
DMG="dist/VitrinMirror-$VER.dmg"
rm -rf build/dmg "$DMG"; mkdir build/dmg
cp -R "$A" build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -volname "$NAME" -srcfolder build/dmg -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp --sign "$SIGN" "$DMG"
KEY_ID=$(grep "^SBFFARSI_ASC_KEY_ID=" ~/.env.dev | cut -d= -f2- | tr -d "\"")
ISSUER=$(grep '^SBFFARSI_ASC_ISSUER_ID=' ~/.env.dev | cut -d= -f2- | tr -d '"')
xcrun notarytool submit "$DMG" --key ~/.appstoreconnect/private_keys/AuthKey_$KEY_ID.p8 --key-id $KEY_ID --issuer "$ISSUER" --wait
xcrun stapler staple "$DMG"
spctl -a -t open --context context:primary-signature -v "$DMG"
echo "RELEASE OK: $DMG"
