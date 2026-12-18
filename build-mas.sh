#!/bin/bash
# Mac App Store edition of Vitrin Mirror (sandboxed, cable + frames, Pro via Apple in-app purchase, no GPL wireless code)
#   bash build-mas.sh          -> build/mas/Vitrin Mirror.app + dist/VitrinMirror-MAS-<ver>.pkg
#   bash build-mas.sh upload   -> also upload the pkg to App Store Connect
set -e
cd "$(dirname "$0")"
VER=1.4
BUILD=$(date +%Y%m%d%H%M)
NAME="Vitrin Mirror"
BID=com.vitrinnetwork.vitrinmirror
TEAM=SR83Z77M8S
SIGN="Apple Distribution: Amin Fardin ($TEAM)"
ISIGN="3rd Party Mac Developer Installer: Amin Fardin ($TEAM)"
PROFILE=build/VitrinMirror_MAS.provisionprofile
OUT=build/mas
A="$OUT/$NAME.app"
mkdir -p "$OUT" dist
rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
for ARCH in arm64 x86_64; do
  swiftc -swift-version 5 -O -D MAS -target $ARCH-apple-macos14.0 src/main.swift src/License.swift src/Store.swift src/Update.swift \
    -framework Cocoa -framework AVFoundation -framework CoreMediaIO -framework VideoToolbox -framework CoreImage -framework IOKit -framework StoreKit \
    -o build/VitrinMirrorMAS-$ARCH
done
lipo -create build/VitrinMirrorMAS-arm64 build/VitrinMirrorMAS-x86_64 -output "$A/Contents/MacOS/VitrinMirror"
cp "Vitrin Mirror.app/Contents/Resources/AppIcon.icns" "$A/Contents/Resources/AppIcon.icns" 2>/dev/null || { bash build.sh >/dev/null; cp "Vitrin Mirror.app/Contents/Resources/AppIcon.icns" "$A/Contents/Resources/"; }
# App Store requires an asset catalog (Assets.car) with the app icon
XC=build/mas-assets/Assets.xcassets; SET=$XC/AppIcon.appiconset
rm -rf build/mas-assets; mkdir -p "$SET"
echo '{"info":{"version":1,"author":"xcode"}}' > "$XC/Contents.json"
IMGS=""
for s in 16 32 128 256 512; do
  sips -z $s $s site-assets/icon-1024.png --out "$SET/icon_${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) site-assets/icon-1024.png --out "$SET/icon_${s}@2x.png" >/dev/null
  IMGS="$IMGS{\"idiom\":\"mac\",\"size\":\"${s}x${s}\",\"scale\":\"1x\",\"filename\":\"icon_${s}.png\"},{\"idiom\":\"mac\",\"size\":\"${s}x${s}\",\"scale\":\"2x\",\"filename\":\"icon_${s}@2x.png\"},"
done
echo "{\"images\":[${IMGS%,}],\"info\":{\"version\":1,\"author\":\"xcode\"}}" > "$SET/Contents.json"
xcrun actool "$XC" --compile "$A/Contents/Resources" --platform macosx --minimum-deployment-target 14.0 \
  --app-icon AppIcon --output-partial-info-plist build/mas-assets/partial.plist >/dev/null
[ -f "$A/Contents/Resources/Assets.car" ] || { echo "actool failed: no Assets.car"; exit 1; }
cp "$PROFILE" "$A/Contents/embedded.provisionprofile"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleExecutable</key><string>VitrinMirror</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VER</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHumanReadableCopyright</key><string>© 2026 Vitrin Network GmbH</string>
<key>NSCameraUsageDescription</key><string>macOS shows an iPhone connected with a cable as a camera. Vitrin Mirror uses it only to show the iPhone screen.</string>
<key>NSHighResolutionCapable</key><true/>
<key>ITSAppUsesNonExemptEncryption</key><false/>
</dict></plist>
P
cat > build/mas-entitlements.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.application-identifier</key><string>$TEAM.$BID</string>
<key>com.apple.developer.team-identifier</key><string>$TEAM</string>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.network.client</key><true/>
<key>com.apple.security.device.camera</key><true/>
<key>com.apple.security.files.user-selected.read-only</key><true/>
<key>com.apple.security.assets.pictures.read-write</key><true/>
<key>com.apple.security.assets.movies.read-write</key><true/>
</dict></plist>
P
codesign --force --timestamp --options runtime --entitlements build/mas-entitlements.plist --sign "$SIGN" "$A"
codesign --verify --strict "$A"
PKG="dist/VitrinMirror-MAS-$VER-$BUILD.pkg"
productbuild --component "$A" /Applications --sign "$ISIGN" "$PKG"
echo "MAS OK: $PKG  (version $VER build $BUILD)"
[ "$1" = "upload" ] || exit 0
KEY_ID=WXNQ4566FV
ISSUER=$(grep '^SBFFARSI_ASC_ISSUER_ID=' ~/.env.dev | cut -d= -f2- | tr -d '"')
mkdir -p ~/.appstoreconnect/private_keys
xcrun altool --upload-app -t macos -f "$PKG" --apiKey $KEY_ID --apiIssuer "$ISSUER" 2>&1 | tail -5
