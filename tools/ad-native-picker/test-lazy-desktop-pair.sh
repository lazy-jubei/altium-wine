#!/bin/bash
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
. "$H/release-payload.sh"
ad_native_open_lazy_admitted 1 x86_64 GenuineIntel 0 0
for args in '0 x86_64 GenuineIntel 0 0' '1 arm64 Apple 1 0' '1 x86_64 GenuineIntel 1 1' '1 x86_64 AuthenticAMD 0 0' '1 x86_64 unknown 0 0'; do
    # Five fixed, synthetic policy tokens only.
    if ad_native_open_lazy_admitted $args; then echo 'unsafe profile accepted' >&2; exit 1; fi
done
[ "$#" -eq 3 ] || { echo 'Usage: test-lazy-desktop-pair.sh clean-comdlg32 clean-shell32 trusted-helper-dir' >&2; exit 1; }
ad_native_open_verify_payload "$1" "$2" "$3"
if ad_native_open_verify_payload "$1" "$1" "$3" || ad_native_open_verify_payload "$2" "$2" "$3" || ad_native_open_verify_payload "$1" "$2.missing" "$3"; then
    echo 'partial or mismatched pair accepted' >&2; exit 1
fi
# Verify default, opt-out and process-local environment clearing from actual source.
grep -Fq 'AD26_NATIVE_OPEN_LAZY_DESKTOP="${AD26_NATIVE_OPEN_LAZY_DESKTOP:-0}"' "$H/../../config.sh"
grep -Fq 'WINE_MAC_FILE_DIALOG_REVIEW_LAZY_DESKTOP' "$H/../../altium-wine.sh"
echo 'PASS genuine Intel opt-in, default/off/ARM/Rosetta/unknown refusals, exact helper + pair, partial/mismatched refusal'
