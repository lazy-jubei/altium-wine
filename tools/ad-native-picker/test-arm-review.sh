#!/bin/bash
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
. "$H/release-payload.sh"
accept=(1 1 arm64 1 0 Mac16,12 15.8.4 "$ad_native_open_editor_sha")
ad_native_open_arm_review_admitted "${accept[@]}"
ad_native_open_arm_review_admitted 1 1 x86_64 1 1 Mac16,12 15.8.4 "$ad_native_open_editor_sha"
# Every admission field independently fails closed.
for i in 0 1 2 3 4 5 6 7; do
    bad=("${accept[@]}"); bad[$i]=unknown
    if ad_native_open_arm_review_admitted "${bad[@]}"; then echo "unsafe ARM field $i accepted" >&2; exit 1; fi
done
translated=(1 1 x86_64 1 1 Mac16,12 15.8.4 "$ad_native_open_editor_sha")
for i in 0 1 2 3 4 5 6 7; do
    bad=("${translated[@]}"); bad[$i]=unknown
    if ad_native_open_arm_review_admitted "${bad[@]}"; then echo "unsafe translated field $i accepted" >&2; exit 1; fi
done
for review in 0 '' 2; do
    if ad_native_open_arm_review_admitted 1 "$review" arm64 1 0 Mac16,12 15.8.4 "$ad_native_open_editor_sha"; then exit 1; fi
done
if ad_native_open_arm_review_admitted 0 1 arm64 1 0 Mac16,12 15.8.4 "$ad_native_open_editor_sha" ||
   ad_native_open_arm_review_admitted 1 1 x86_64 1 0 Mac16,12 15.8.4 "$ad_native_open_editor_sha" ||
   ad_native_open_arm_review_admitted 1 1 arm64 1 1 Mac16,12 15.8.4 "$ad_native_open_editor_sha" ||
   ad_native_open_arm_review_admitted 1 1 x86_64 0 1 Mac16,12 15.8.4 "$ad_native_open_editor_sha" ||
   ad_native_open_arm_review_admitted 1 1 arm64 1 '' Mac16,12 15.8.4 "$ad_native_open_editor_sha" ||
   ad_native_open_lazy_admitted 1 arm64 Apple 1 0 ||
   ad_native_open_lazy_admitted 1 x86_64 GenuineIntel 1 1; then exit 1; fi
(unset AD26_NATIVE_OPEN AD26_NATIVE_OPEN_ARM_REVIEW; . "$H/../../config.sh"; [ "$AD26_NATIVE_OPEN" = 1 ] && [ "$AD26_NATIVE_OPEN_ARM_REVIEW" = 1 ])
(AD26_NATIVE_OPEN=0 AD26_NATIVE_OPEN_ARM_REVIEW=1; . "$H/../../config.sh"; [ "$AD26_NATIVE_OPEN" = 0 ] && [ "$AD26_NATIVE_OPEN_ARM_REVIEW" = 1 ])
(AD26_NATIVE_OPEN=1 AD26_NATIVE_OPEN_ARM_REVIEW=0; . "$H/../../config.sh"; [ "$AD26_NATIVE_OPEN" = 1 ] && [ "$AD26_NATIVE_OPEN_ARM_REVIEW" = 0 ])
(AD26_NATIVE_OPEN=0 AD26_NATIVE_OPEN_ARM_REVIEW=0; . "$H/../../config.sh"; [ "$AD26_NATIVE_OPEN" = 0 ] && [ "$AD26_NATIVE_OPEN_ARM_REVIEW" = 0 ])
ad_native_open_profile_admitted 1 x86_64 GenuineIntel 0 0 15 "$ad_native_open_editor_sha"
# Synthetic prefix header only; no real registry contents. Refuse a changed,
# missing, late, or symlinked header.
t="$(mktemp -d /tmp/ad-arm-header-test.XXXXXXXX)"
trap 'rm -rf "$t"' EXIT
printf 'WINE REGISTRY Version 2\n;; All keys relative to \\Machine\n#arch=win64\n' > "$t/header"
ad_native_open_win64_header "$t/header"
printf '#arch=win32\n' > "$t/win32"
{ for i in $(seq 1 40); do printf 'synthetic\n'; done; printf '#arch=win64\n'; } > "$t/late"
ln -s "$t/header" "$t/link"
for f in win32 late link missing; do
    if ad_native_open_win64_header "$t/$f"; then echo 'unsafe prefix header accepted' >&2; exit 1; fi
done
echo 'PASS ARM guarded default on, exact positive, all eight field negatives, explicit opt-out, matched native/translated shell only, no lazy ARM, Intel unchanged'
# Optional actual host metadata-only validation. No editor, helper or Wine execution.
if [ "$#" = 1 ]; then
    root="$1"; app="$HOME/Applications/Altium Designer.app"; rt="$root/wine-patched/Wine Staging.app/Contents/Resources/wine"
    h="$root/kit/modules/ad-native-picker"; x="$root/volume/prefix/drive_c/Program Files/Altium/AD26/X2.EXE"
    xsha=$(shasum -a256 < "$x" | cut -d ' ' -f1)
    ad_native_open_arm_review_admitted 1 1 "$(uname -m)" "$(sysctl -n hw.optional.arm64)" "$(sysctl -in sysctl.proc_translated)" "$(sysctl -n hw.model)" "$(sw_vers -productVersion)" "$xsha"
    ad_native_open_verify_arm_runtime "$app/Contents/MacOS/wine" "$rt/lib/wine/x86_64-unix/wine" "$rt/bin" "$root/volume/prefix" "$h"
    ad_native_open_verify_payload "$rt/lib/wine/x86_64-windows/comdlg32.dll" "$rt/lib/wine/x86_64-windows/shell32.dll" "$h"
    if ad_native_open_verify_arm_runtime "$app/Contents/MacOS/wineserver" "$rt/lib/wine/x86_64-unix/wine" "$rt/bin" "$root/volume/prefix" "$h" ||
       ad_native_open_verify_arm_runtime "$app/Contents/MacOS/wine" "$rt/lib/wine/x86_64-unix/ntdll.so" "$rt/bin" "$root/volume/prefix" "$h" ||
       ad_native_open_verify_arm_runtime "$app/Contents/MacOS/wine" "$rt/lib/wine/x86_64-unix/wine" "$rt/bin" "$root/volume/prefix" "$h.missing"; then exit 1; fi
    echo 'PASS actual Air exact runtime, genuine signed Rosetta leaf pair, universal helper, exact PE pair; wrong leaf/argv/folder refused'
fi
