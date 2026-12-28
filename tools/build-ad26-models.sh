#!/bin/bash
# Build the AD26 model helper and its loader; installs nothing into Altium.
# zlib comes from the Wine source that build-patched-wine.sh unpacks (or ZLIB_SOURCE).
set -euo pipefail
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="${ALTIUM_WINE_ROOT:-$HOME/AltiumWine}"
LLVM="${LLVM_MINGW:-$ROOT/tools/llvm-mingw}"
ZLIB="${ZLIB_SOURCE:-$ROOT/build/src-wine-11.16/libs/zlib}"
OUTPUT="${1:-$ROOT/build/ad26-models}"
[ -f "$ZLIB/inflate.c" ] || { echo "Set ZLIB_SOURCE to Wine's libs/zlib directory (not in $ZLIB)." >&2; exit 1; }
mkdir -p "$OUTPUT"
"$LLVM/bin/x86_64-w64-mingw32-clang" -O2 -Wall -Wextra -Werror -fms-extensions -shared -s \
    -I"$ZLIB" "$KIT_DIR/tools/ad26-models.c" \
    "$ZLIB/inflate.c" "$ZLIB/inftrees.c" "$ZLIB/inffast.c" "$ZLIB/adler32.c" "$ZLIB/crc32.c" \
    -loleaut32 -luser32 -o "$OUTPUT/ad26-models.dll"
"$LLVM/bin/x86_64-w64-mingw32-clang" -O2 -Wall -Wextra -Werror -municode -s \
    "$KIT_DIR/tools/ad26-models-loader.c" -o "$OUTPUT/ad26-models-loader.exe"
(cd "$OUTPUT" && shasum -a 256 ad26-models.dll ad26-models-loader.exe > SHA256SUMS)
printf 'Built model helper: %s\n' "$OUTPUT"
