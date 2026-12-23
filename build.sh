#!/bin/zsh
# Builds Sift.app and puts it in /Applications. Needs only Apple's command line tools.
set -e
cd "${0:A:h}"; A=build/Sift.app; BID=local.sift
[ "$1" = "test" ] && { A=build/SiftTest.app; BID=local.sift.test; }     # separate settings, so tests never touch the real ones
signing=(--sign -)
keychain="$HOME/Library/Keychains/sift-signing.keychain-db"
identity=FA92DA72F49A6224A9762A9E7742EA9E879A5238
if [[ "$1" != test && -f "$keychain" ]]; then
    /usr/bin/security unlock-keychain -p '' "$keychain"
    signing=(--sign "$identity" --keychain "$keychain")
elif [[ "$1" == install && -d /Applications/Sift.app ]] &&
     /usr/bin/codesign -d -r- /Applications/Sift.app 2>&1 | grep -qi "$identity"; then
    echo 'Run ./setup-signing.sh once to preserve the installed Sift signature.' >&2
    exit 1
fi
rm -rf "$A" build/Sift.iconset; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources" build/Sift.iconset
# Without -target the app would only open on the macOS version that built it.
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" -o "$A/Contents/MacOS/Sift" Sources/*.swift
swiftc -o build/icon icon.swift && build/icon build/Sift.iconset && iconutil -c icns -o "$A/Contents/Resources/Sift.icns" build/Sift.iconset
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Sift</string><key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleExecutable</key><string>Sift</string><key>CFBundleIconFile</key><string>Sift</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0.2</string><key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
<key>NSDesktopFolderUsageDescription</key><string>To show the photos in your folder and put your picks next to it.</string>
<key>NSDocumentsFolderUsageDescription</key><string>To show the photos in your folder and put your picks next to it.</string>
<key>NSDownloadsFolderUsageDescription</key><string>To show the photos in your folder and put your picks next to it.</string>
<key>NSRemovableVolumesUsageDescription</key><string>To read photos from your camera card.</string>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Folder</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Alternate</string><key>LSItemContentTypes</key><array><string>public.folder</string></array></dict></array>
</dict></plist>
P
/usr/bin/codesign --force "${signing[@]}" "$A"
[ "$1" = "install" ] && { rm -rf /Applications/Sift.app; ditto "$A" /Applications/Sift.app; echo installed; } || echo built
