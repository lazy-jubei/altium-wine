#!/bin/bash
# Produces a signed regular helper + launcher in a caller-provided scratch folder.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
O="${1:?pass separate output directory}"
mkdir -p "$O"
for arch in x86_64 arm64; do
  swiftc -O -target "$arch-apple-macos15.0" "$H/main.swift" -o "$O/helper-$arch"
done
lipo -create "$O/helper-x86_64" "$O/helper-arm64" -output "$O/ad-native-picker"
codesign --force --sign - "$O/ad-native-picker"
codesign --verify --strict "$O/ad-native-picker"
swiftc -D PICKER_QA -target "$(uname -m)-apple-macos15.0" "$H/main.swift" -o "$O/protocol-test"
"$O/protocol-test" --protocol-test
app="$O/Altium Native File Picker.app"
mkdir -p "$app/Contents/MacOS"
cp "$O/ad-native-picker" "$app/Contents/MacOS/ad-native-picker"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.altium-wine.native-file-picker</string>
<key>CFBundleName</key><string>Altium Native File Picker</string>
<key>CFBundleExecutable</key><string>ad-native-picker</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$app"
codesign --verify --strict "$app"
lipo -info "$O/ad-native-picker"
