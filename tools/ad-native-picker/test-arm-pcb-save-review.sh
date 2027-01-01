#!/bin/bash
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
. "$H/release-payload.sh"
for shell in native translated; do
    if [ "$shell" = native ]; then arch=arm64; translated=0; else arch=x86_64; translated=1; fi
    good=(1 1 1 1 "$arch" 1 "$translated" Mac16,12 15.8.4 "$ad_native_open_editor_sha")
    ad_native_pcb_save_arm_admitted "${good[@]}"
    for i in 0 1 2 3 4 5 6 7 8 9; do
        bad=("${good[@]}"); bad[$i]=unknown
        if ad_native_pcb_save_arm_admitted "${bad[@]}"; then exit 1; fi
    done
    for i in 0 1 2 3; do
        bad=("${good[@]}"); bad[$i]=0
        if ad_native_pcb_save_arm_admitted "${bad[@]}"; then exit 1; fi
    done
    bad=("${good[@]}"); bad[6]=$((1-translated))
    if ad_native_pcb_save_arm_admitted "${bad[@]}"; then exit 1; fi
done
(unset AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW; . "$H/../../config.sh"; [ "$AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW" = 0 ] && [ "$AD26_NATIVE_PCB_NEW_SAVE_REVIEW" = 1 ])
(AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW=1; . "$H/../../config.sh"; [ "$AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW" = 1 ])
grep -Fq '[ "$ad26_external_arm_save_off" != 1 ] || AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW=0' "$H/../../altium-wine.sh"
grep -Fq '[ "$save_route" = 1 ] && \' "$H/../../altium-wine.sh"
grep -Fq 'ad_native_open_verify_arm_runtime "$EDITOR_LOADER" "$EDITOR_ARGV0" "$WINE_BIN_DIR" "$PREFIX" "$helper" &&' "$H/../../altium-wine.sh"
echo 'PASS exact ARM native + Rosetta review, 30 negative field/opt-out controls, defaults and guards'
