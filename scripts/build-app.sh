#!/bin/bash
# Builds dist/Droidferry.app. UNIVERSAL=1 adds Intel. ZIP=1 also makes the two zips a release needs. SIGN_IDENTITY signs for distribution.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(-c release); [ "${UNIVERSAL:-0}" = 1 ] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}" --product Droidferry
app=dist/Droidferry.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$(swift build "${flags[@]}" --show-bin-path)/Droidferry" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.droidferry.Droidferry</string>
<key>CFBundleName</key><string>Droidferry</string>
<key>CFBundleExecutable</key><string>Droidferry</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION:-0.1.3}</string>
<key>CFBundleVersion</key><string>4</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>File to send to the phone</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>None</string>
<key>LSItemContentTypes</key><array><string>public.item</string><string>public.data</string><string>public.folder</string></array>
</dict></array>
<key>NSDownloadsFolderUsageDescription</key><string>Droidferry saves files from your phone here.</string>
<key>NSDesktopFolderUsageDescription</key><string>Droidferry copies files between your phone and the Desktop.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Droidferry copies files between your phone and Documents.</string>
</dict></plist>
P
# Debug info names the folders of whoever built it.
strip -S "$app/Contents/MacOS/Droidferry"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"
if [ "${ZIP:-0}" = 1 ]; then
  zip="dist/Droidferry-${VERSION:-0.1.3}.zip"
  rm -f "$zip"; ditto -c -k --keepParent "$app" "$zip"
  # The README's download link asks for this name, so every release needs both files.
  cp "$zip" dist/Droidferry.zip
  echo "Built $zip and dist/Droidferry.zip"
fi
