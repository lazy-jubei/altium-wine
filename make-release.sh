#!/bin/bash
# make-release.sh - package the downloadable installer and kit. Writes files locally; uploading
# them (e.g. as GitHub release assets) is a separate, manual step.
#
# Usage:  bash make-release.sh --version v1.0 --url BASE_URL --modules DIR
#                             [--ad26-dxvk DIR] [--linux-modules DIR] [--linux-dxvk DIR] [--out DIR]
#                             [--native-open-helper DIR --native-open-source WINE_11_16_TAR_XZ]
#
#   --version  release name, used in the asset file names
#   --url      where the assets will be downloadable, e.g.
#              https://github.com/OWNER/altium-wine/releases/download/v1.0
#   --modules  output of: bash build-patched-wine.sh --export DIR  (modules and SHA256SUMS)
#   --ad26-dxvk output of: bash tools/build-ad26-dxvk.sh (default: ~/AltiumWine/build/ad26-dxvk/output)
#   --linux-modules Linux build-patched-wine.sh output directory (includes matching Wine source in the release)
#   --linux-dxvk output of tools/build-linux-dxvk.sh (defaults to dxvk-linux/output next to wine-linux-output)
#   --out      output folder (default: ./dist/VERSION)
#
# Output: install.sh (stamped with the URL and checksums), altium-wine-kit-VERSION.tar.gz,
# altium-wine-modules-VERSION.tar.gz, SHA256SUMS. Users then run:
#   curl -fsSL BASE_URL/install.sh -o install.sh && bash install.sh

set -euo pipefail

KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="" URL="" MODULES="" OUT=""
LINUX_MODULES="" LINUX_SOURCE_ARCHIVE="" LINUX_DXVK=""
NATIVE_OPEN_HELPER="" NATIVE_OPEN_SOURCE="" NATIVE_OPEN_SOURCE_ASSET=""
AD26_DXVK="${AD26_DXVK_BUILD_ROOT:-${ALTIUM_WINE_ROOT:-$HOME/AltiumWine}/build/ad26-dxvk}/output"
while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION="$2"; shift 2 ;;
        --url)     URL="${2%/}"; shift 2 ;;
        --modules) MODULES="$2"; shift 2 ;;
        --ad26-dxvk) AD26_DXVK="$2"; shift 2 ;;
        --linux-modules|--linux-gdiplus) LINUX_MODULES="$2"; shift 2 ;;
        --linux-dxvk) LINUX_DXVK="$2"; shift 2 ;;
        --native-open-helper) NATIVE_OPEN_HELPER="$2"; shift 2 ;;
        --native-open-source) NATIVE_OPEN_SOURCE="$2"; shift 2 ;;
        --out)     OUT="$2"; shift 2 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done
[ -n "$VERSION" ] && [ -n "$URL" ] && [ -n "$MODULES" ] || { sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
case "$VERSION" in *[!A-Za-z0-9._-]*) echo "Version may only use letters, digits, . _ -" >&2; exit 1 ;; esac
OUT="${OUT:-$KIT_DIR/dist/$VERSION}"

MODULE_FILES="altium-gdi-copy-arm64 altium-ui-ready.exe altium-browser-launch.exe ad26-models.dll ad26-models-loader.exe winemac.so win32u.so d2d1.dll dwrite.dll winhttp.dll gdiplus.dll gdiplus-i386.dll ole32.dll ole32-i386.dll msado15.dll msado15-i386.dll d3dx9_43-i386.dll kernelbase-i386.dll d3d9-i386.dll wined3d-i386.dll wined3d.dll wow64cpu.dll user32.dll ntdll.so wineserver SHA256SUMS"
if [ -n "$NATIVE_OPEN_HELPER" ] || [ -n "$NATIVE_OPEN_SOURCE" ] || [ -e "$MODULES/comdlg32.dll" ] || [ -L "$MODULES/comdlg32.dll" ] || [ -e "$MODULES/shell32.dll" ] || [ -L "$MODULES/shell32.dll" ]; then
    . "$KIT_DIR/tools/ad-native-picker/release-payload.sh"
    [ -n "$NATIVE_OPEN_HELPER" ] && [ -n "$NATIVE_OPEN_SOURCE" ] &&
        ad_native_open_verify_payload "$MODULES/comdlg32.dll" "$MODULES/shell32.dll" "$NATIVE_OPEN_HELPER" &&
        ad_native_open_hash_matches "$NATIVE_OPEN_SOURCE" "$ad_native_open_source_sha" &&
        (cd "$MODULES" && shasum -a 256 comdlg32.dll | grep -Fx -f - SHA256SUMS >/dev/null &&
        shasum -a 256 shell32.dll | grep -Fx -f - SHA256SUMS >/dev/null) ||
        { echo "Missing or unverified exact native Open payload/source; refusing partial package" >&2; exit 1; }
    MODULE_FILES="${MODULE_FILES% SHA256SUMS} comdlg32.dll shell32.dll SHA256SUMS"
fi
for f in $MODULE_FILES; do
    [ -f "$MODULES/$f" ] || { echo "$MODULES/$f missing (make it with build-patched-wine.sh --export)" >&2; exit 1; }
done
( cd "$MODULES" && shasum -a 256 -c SHA256SUMS >/dev/null ) || { echo "Checksums in $MODULES don't match" >&2; exit 1; }

for f in d3d11.dll d3d10core.dll SHA256SUMS licenses/DXVK.txt; do
    [ -s "$AD26_DXVK/$f" ] || { echo "$AD26_DXVK/$f missing (run tools/build-ad26-dxvk.sh)" >&2; exit 1; }
done
( cd "$AD26_DXVK" && shasum -a 256 d3d11.dll d3d10core.dll | cmp -s - SHA256SUMS ) \
    || { echo "DXVK checksums in $AD26_DXVK don't match" >&2; exit 1; }

# The Linux kit must be usable without a compiler or a second download.
if [ -z "$LINUX_DXVK" ]; then
    if [ -n "$LINUX_MODULES" ]; then
        LINUX_DXVK="$(dirname "$LINUX_MODULES")/dxvk-linux/output"
    else
        LINUX_DXVK="${ALTIUM_WINE_ROOT:-$HOME/AltiumWineLinux}/build/dxvk-linux/output"
    fi
fi
linux_dxvk_files=(d3d11.dll dxgi.dll d3d10core.dll check-dxvk.exe licenses/{DXVK,dxbc-spirv,libdisplay-info}.txt)
( cd "$LINUX_DXVK" && shasum -a 256 "${linux_dxvk_files[@]}" | cmp -s - SHA256SUMS ) \
    || { echo "Missing or invalid Linux DXVK. Run tools/build-linux-dxvk.sh on Linux and pass --linux-dxvk DIR." >&2; exit 1; }

# The app that setup installs is signed once, here, so users never handle a certificate.
APP_TGZ="$KIT_DIR/tools/app/signed-app.tar.gz"
APP_CHECK="$(mktemp -d)"
{ [ -s "$APP_TGZ" ] && [ -s "$APP_TGZ.loader-sha256" ] && tar -xzf "$APP_TGZ" -C "$APP_CHECK" &&
    codesign --verify --strict "$APP_CHECK/Altium Designer.app" &&
    codesign -d -r- "$APP_CHECK/Altium Designer.app" 2>&1 | grep -qi 25C1F34C598BB5E88893816DE78E7FB382F6D8FF &&
    cmp -s "$KIT_DIR/tools/app/altium-wine-launcher" "$APP_CHECK/Altium Designer.app/Contents/MacOS/altium-wine-launcher" &&
    cmp -s "$MODULES/wineserver" "$APP_CHECK/Altium Designer.app/Contents/MacOS/wineserver"; } \
    || { echo "tools/app/signed-app.tar.gz is missing or out of date (run tools/build-signed-app.sh)" >&2; exit 1; }

mkdir -p "$OUT"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

# Kit: everything except logs, local settings and release output.
mkdir -p "$STAGE/kit"
( cd "$KIT_DIR" && tar -cf - --exclude ./logs --exclude ./dist --exclude ./config.local.sh \
    --exclude ./.git --exclude ./.github --exclude ./__pycache__ \
    --exclude ./renderers/ad26-dxvk-intel --exclude ./renderers/ad26-dxvk-linux --exclude ./modules/linux-gdiplus --exclude ./modules/linux --exclude ./modules/ad26-models --exclude ./modules/ad-native-picker \
    --exclude '.DS_Store' --exclude '*.bak' --exclude '*.pyc' --exclude '*.out' \
    --exclude './tools/VaultDpiFix/bin' --exclude './tools/VaultDpiFix/obj' \
    --exclude './diagnostics/VaultCodecCheck/bin' --exclude './diagnostics/VaultCodecCheck/obj' . ) | tar -xf - -C "$STAGE/kit"
mkdir -p "$STAGE/kit/logs"
DXVK_STAGE="$STAGE/kit/renderers/ad26-dxvk-intel"
mkdir -p "$DXVK_STAGE/licenses"
cp "$AD26_DXVK/d3d11.dll" "$AD26_DXVK/d3d10core.dll" "$AD26_DXVK/SHA256SUMS" "$DXVK_STAGE/"
cp "$AD26_DXVK/licenses/DXVK.txt" "$DXVK_STAGE/licenses/"
LINUX_DXVK_STAGE="$STAGE/kit/renderers/ad26-dxvk-linux"
mkdir -p "$LINUX_DXVK_STAGE/licenses"
for file in "${linux_dxvk_files[@]}" SHA256SUMS; do
    cp "$LINUX_DXVK/$file" "$LINUX_DXVK_STAGE/$file"
done
# These Windows PE files are portable. Linux installs only the kit archive.
mkdir -p "$STAGE/kit/modules/ad26-models"
cp "$MODULES/ad26-models.dll" "$MODULES/ad26-models-loader.exe" "$STAGE/kit/modules/ad26-models/"
if [ -n "$LINUX_MODULES" ]; then
    LINUX_WINE_SCRIPT="$KIT_DIR/tools/altium-wine-linux.sh"
    LINUX_WINE_REV="$(sed -n 's/^WINE_SOURCE_REV=//p' "$LINUX_WINE_SCRIPT")"
    LINUX_WINE_TAG="$(sed -n 's/^WINE_TAG=//p' "$LINUX_WINE_SCRIPT")"
    LINUX_WINE_SOURCE="$LINUX_MODULES/../wine-linux-source"
    [[ $LINUX_WINE_REV =~ ^[0-9a-f]{40}$ && $LINUX_WINE_TAG =~ ^[0-9]+\.[0-9]+$ &&
        "$(git -C "$LINUX_WINE_SOURCE" rev-parse HEAD)" = "$LINUX_WINE_REV" ]] \
        || { echo "Missing matching Wine source next to $LINUX_MODULES" >&2; exit 1; }
    LINUX_MODULES_STAGE="$STAGE/kit/modules/linux/$LINUX_WINE_REV"
    mkdir -p "$LINUX_MODULES_STAGE"
    linux_files=(gdiplus.dll gdiplus-i386.dll winhttp.dll d2d1.dll dwrite.dll ole32.dll ole32-i386.dll)
    for f in "${linux_files[@]}"; do
        [ -s "$LINUX_MODULES/$f" ] || { echo "Missing $LINUX_MODULES/$f" >&2; exit 1; }
        cp "$LINUX_MODULES/$f" "$LINUX_MODULES_STAGE/"
    done
    ( cd "$LINUX_MODULES_STAGE" && shasum -a 256 "${linux_files[@]}" > SHA256SUMS )
    LINUX_SOURCE_ARCHIVE="wine-linux-$LINUX_WINE_TAG-source.tar.gz"
    git -C "$LINUX_WINE_SOURCE" archive --format=tar.gz --prefix="wine-$LINUX_WINE_TAG/" "$LINUX_WINE_REV" \
        > "$OUT/$LINUX_SOURCE_ARCHIVE"
fi
if [ -n "$NATIVE_OPEN_HELPER" ]; then
    PICKER_STAGE="$STAGE/kit/modules/ad-native-picker"
    mkdir -p "$PICKER_STAGE"
    cp -p "$NATIVE_OPEN_HELPER/ad-native-picker" "$PICKER_STAGE/"
    ditto "$NATIVE_OPEN_HELPER/Altium Native File Picker.app" "$PICKER_STAGE/Altium Native File Picker.app"
    ad_native_open_verify_helper "$PICKER_STAGE" || { echo "Staged native picker signature/hash failed" >&2; exit 1; }
    NATIVE_OPEN_SOURCE_ASSET="wine-11.16-native-open-source.tar.xz"
    cp "$NATIVE_OPEN_SOURCE" "$OUT/$NATIVE_OPEN_SOURCE_ASSET"
    ad_native_open_hash_matches "$OUT/$NATIVE_OPEN_SOURCE_ASSET" "$ad_native_open_source_sha" || exit 1
fi
printf '%s\n' "$VERSION" > "$STAGE/kit/.release-version"
KIT_TGZ="altium-wine-kit-$VERSION.tar.gz"
COPYFILE_DISABLE=1 tar -czf "$OUT/$KIT_TGZ" -C "$STAGE" kit

# Patched Wine modules (LGPL; the patches that produce them are in the kit).
mkdir -p "$STAGE/modules"
for f in $MODULE_FILES; do cp "$MODULES/$f" "$STAGE/modules/"; done
if [ -d "$MODULES/dxmt" ]; then
    . "$KIT_DIR/tools/dxmt-files.sh"
    mkdir "$STAGE/modules/dxmt"
    for module in $DXMT_FILES; do
        [ -s "$MODULES/$module" ] || { echo "DXMT module missing: $module" >&2; exit 1; }
        cp "$MODULES/$module" "$STAGE/modules/$module"
    done
else
    DXMT_FILES=""
fi
# Write a manifest for the exact files distributed in this archive.
( cd "$STAGE/modules" && shasum -a 256 ${MODULE_FILES% SHA256SUMS} $DXMT_FILES > SHA256SUMS )
[ -f "$MODULES/PATCHES" ] && cp "$MODULES/PATCHES" "$STAGE/modules/"
cp "$KIT_DIR/LICENSE" "$KIT_DIR/NOTICE" "$STAGE/modules/"
cp "$KIT_DIR/docs/wine-sources.md" "$STAGE/modules/"
MOD_TGZ="altium-wine-modules-$VERSION.tar.gz"
COPYFILE_DISABLE=1 tar -czf "$OUT/$MOD_TGZ" -C "$STAGE" modules

sha() { shasum -a 256 "$1" | awk '{print $1}'; }
KIT_SHA="$(sha "$OUT/$KIT_TGZ")"
MOD_SHA="$(sha "$OUT/$MOD_TGZ")"

# Stamp install.sh; refuse if the stamp lines aren't exactly where expected.
stamp() { grep -cE "^$1=\"(dev)?\"\$" "$KIT_DIR/install.sh"; }
for v in KIT_VERSION RELEASE_URL KIT_SHA256 MODULES_SHA256; do
    [ "$(stamp $v)" = 1 ] || { echo "install.sh: stamp line for $v not found" >&2; exit 1; }
done
sed -e "s|^KIT_VERSION=\"dev\"\$|KIT_VERSION=\"$VERSION\"|" \
    -e "s|^RELEASE_URL=\"\"\$|RELEASE_URL=\"$URL\"|" \
    -e "s|^KIT_SHA256=\"\"\$|KIT_SHA256=\"$KIT_SHA\"|" \
    -e "s|^MODULES_SHA256=\"\"\$|MODULES_SHA256=\"$MOD_SHA\"|" \
    "$KIT_DIR/install.sh" > "$OUT/install.sh"
chmod +x "$OUT/install.sh"
bash -n "$OUT/install.sh"

( cd "$OUT" && shasum -a 256 install.sh "$KIT_TGZ" "$MOD_TGZ" ${LINUX_SOURCE_ARCHIVE:+"$LINUX_SOURCE_ARCHIVE"} ${NATIVE_OPEN_SOURCE_ASSET:+"$NATIVE_OPEN_SOURCE_ASSET"} > SHA256SUMS )
echo "Release $VERSION in $OUT:"
ls -la "$OUT"
echo
echo "Upload these files so they are reachable at $URL/<name>, then users run:"
echo "  curl -fsSL $URL/install.sh -o install.sh && bash install.sh"
