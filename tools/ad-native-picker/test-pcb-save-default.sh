#!/bin/bash
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
. "$H/release-payload.sh"
good=(1 x86_64 GenuineIntel '' '' MacPro7,1 15.8.3 "$ad_native_open_editor_sha")
ad_native_pcb_save_admitted "${good[@]}"
ad_native_pcb_save_admitted 1 x86_64 GenuineIntel 0 0 MacPro7,1 15.8.3 "$ad_native_open_editor_sha"
for i in 0 1 2 5 6 7; do
    bad=("${good[@]}"); bad[$i]=unknown
    if ad_native_pcb_save_admitted "${bad[@]}"; then exit 1; fi
done
for i in 4 3; do
    bad=("${good[@]}"); bad[$i]=1
    if ad_native_pcb_save_admitted "${bad[@]}"; then exit 1; fi
done
for opt in 0 '' 2; do
    if ad_native_pcb_save_admitted "$opt" x86_64 GenuineIntel '' '' MacPro7,1 15.8.3 "$ad_native_open_editor_sha"; then exit 1; fi
done
if ad_native_pcb_save_admitted 1 arm64 Apple 1 0 Mac16,12 15.8.4 "$ad_native_open_editor_sha" ||
   ad_native_pcb_save_admitted 1 x86_64 GenuineIntel 1 1 Mac16,12 15.8.4 "$ad_native_open_editor_sha"; then exit 1; fi
(unset AD26_NATIVE_PCB_NEW_SAVE_REVIEW; . "$H/../../config.sh"; [ "$AD26_NATIVE_PCB_NEW_SAVE_REVIEW" = 1 ])
(AD26_NATIVE_PCB_NEW_SAVE_REVIEW=0; . "$H/../../config.sh"; [ "$AD26_NATIVE_PCB_NEW_SAVE_REVIEW" = 0 ])
grep -Fq '[ "$ad26_external_save_off" != 1 ] || AD26_NATIVE_PCB_NEW_SAVE_REVIEW=0' "$H/../../altium-wine.sh"
grep -Fq 'ad_native_open_verify_arm_runtime "$EDITOR_LOADER" "$EDITOR_ARGV0" "$WINE_BIN_DIR" "$PREFIX" "$helper" &&' "$H/../../altium-wine.sh"
echo 'PASS exact Intel model/OS/editor admission, explicit opt-out and all host negatives'
