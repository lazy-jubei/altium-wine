#!/bin/bash
# build-signed-app.sh WINE_LOADER [OUT]: makes tools/app/signed-app.tar.gz, the Altium app that a
# release ships. WINE_LOADER is lib/wine/x86_64-unix/wine of the Wine bundle that setup downloads.
# Needs the maintainer's certificate: macOS remembers its answers by certificate and identifier, so
# always sign with the same one. Its key never belongs in the repo or a release.
set -euo pipefail
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"; NAME="Altium Designer"; ID=local.altium-wine.altium-designer
LOADER="${1:?Usage: build-signed-app.sh WINE_LOADER [OUT]}"; OUT="${2:-$KIT_DIR/tools/app/signed-app.tar.gz}"
CERT="Altium and CircuitMaker on Wine (local)"; CERT_SHA1=25C1F34C598BB5E88893816DE78E7FB382F6D8FF
security find-identity -p codesigning | grep -q "$CERT_SHA1" || { echo "The certificate \"$CERT\" isn't in the keychain." >&2; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT; app="$work/$NAME.app"; c="$app/Contents"
mkdir -p "$c/MacOS" "$c/Resources"
cp "$LOADER" "$c/MacOS/wine"; cp "$KIT_DIR/tools/app/altium-wine-launcher" "$c/MacOS/altium-wine-launcher"
chmod 755 "$c/MacOS/"*; echo "Signed for every Mac, see tools/build-signed-app.sh" > "$c/Resources/altium-wine-signed"
cat > "$c/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>$ID</string>
    <key>CFBundleExecutable</key><string>altium-wine-launcher</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>10.15</string>
    <key>NSPrincipalClass</key><string>WineApplication</string>
</dict>
</plist>
P
eval "$(sed -n '/^name_editor_loader() {/,/^}/p' "$KIT_DIR/altium-wine.sh")"
name_editor_loader "$c/MacOS/wine" "$ID" "$NAME"
codesign --force --timestamp=none --sign "$CERT_SHA1" --identifier "$ID" "$c/MacOS/wine"
codesign --force --timestamp=none --sign "$CERT_SHA1" "$app"
codesign --verify --strict "$app"
codesign -d -r- "$app" 2>&1 | grep -qi "$CERT_SHA1" || { echo "Unexpected signature" >&2; exit 1; }
COPYFILE_DISABLE=1 tar --no-xattrs -czf "$OUT" -C "$work" "$NAME.app"
shasum -a 256 < "$LOADER" | cut -d' ' -f1 > "$OUT.loader-sha256"
echo "Made $OUT"
