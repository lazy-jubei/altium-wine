#!/bin/bash
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
. "$H/policy.sh"
for route in air intel unknown; do
  for request in auto 0 1 true ''; do
    expected=0
    case "$request:$route" in auto:air|1:air|1:intel) expected=1;; esac
    if ad26_popup_owner_requested "$request" "$route"; then actual=1; else actual=0; fi
    [ "$actual" = "$expected" ] || exit 1
  done
done
(unset AD26_OWNER_POPUPS_REVIEW AD26_POPUP_TRACE_REVIEW; . "$H/../../config.sh"; [ "$AD26_OWNER_POPUPS_REVIEW" = 1 ] && [ "$AD26_POPUP_TRACE_REVIEW" = 0 ])
(AD26_OWNER_POPUPS_REVIEW=0; . "$H/../../config.sh"; [ "$AD26_OWNER_POPUPS_REVIEW" = 0 ])
(AD26_OWNER_POPUPS_REVIEW=1; . "$H/../../config.sh"; [ "$AD26_OWNER_POPUPS_REVIEW" = 1 ])
grep -Fq '[ "$ad26_external_popup_off" != 1 ] || AD26_OWNER_POPUPS_REVIEW=0' "$H/../../altium-wine.sh"
grep -Fq 'ad_native_open_verify_arm_runtime "$EDITOR_LOADER" "$EDITOR_ARGV0" "$WINE_BIN_DIR" "$PREFIX" "$helper" || return 0' "$H/../../altium-wine.sh"
grep -Fq 'ad26_popup_owner_requested "$requested" "$route" && fix=1' "$H/../../altium-wine.sh"
echo 'PASS exact default1 Air and Intel, compatibility auto Air-only, opt-outs, unknown modes/host refusals'
