#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
. "$root/tools/ad26-schematic-profile.sh"
. "$root/tools/ad26-depth-transition-profile.sh"
sha="$AD26_SCHEMATIC_PROFILE_SHA256"
d11="$AD26_DEPTH_D3D11_SHA256"
d10="$AD26_DEPTH_D3D10CORE_SHA256"
deny() {
    if ad26_depth_transition_allowed "$@"; then
        echo "Unexpected admission: $*" >&2
        exit 1
    fi
}
unset AD26_AMD_VIA_SPLIT
. "$root/config.sh"
[ "$AD26_AMD_VIA_SPLIT" = 1 ]
ad26_depth_transition_allowed "$AD26_AMD_VIA_SPLIT" x86_64 0 0 GenuineIntel dxvk "$sha" "$d11" "$d10"
ad26_depth_transition_allowed 1 x86_64 '' '' GenuineIntel dxvk "$sha" "$d11" "$d10"
deny 0 x86_64 0 0 GenuineIntel dxvk "$sha" "$d11" "$d10"
deny '' x86_64 0 0 GenuineIntel dxvk "$sha" "$d11" "$d10"
deny 1 arm64 1 0 GenuineIntel dxvk "$sha" "$d11" "$d10"
deny 1 x86_64 1 1 GenuineIntel dxvk "$sha" "$d11" "$d10"
deny 1 x86_64 0 1 GenuineIntel dxvk "$sha" "$d11" "$d10"
deny 1 x86_64 0 0 AuthenticAMD dxvk "$sha" "$d11" "$d10"
deny 1 x86_64 0 0 GenuineIntel dxmt "$sha" "$d11" "$d10"
deny 1 x86_64 0 0 GenuineIntel dxvk unknown "$d11" "$d10"
deny 1 x86_64 0 0 GenuineIntel dxvk "$sha" unknown "$d10"
deny 1 x86_64 0 0 GenuineIntel dxvk "$sha" "$d11" unknown
deny 1 x86_64 0 0 GenuineIntel dxvk "$sha" "$d10" "$d11"
AD26_AMD_VIA_SPLIT=0
. "$root/config.sh"
[ "$AD26_AMD_VIA_SPLIT" = 0 ]
# Pure configure test: synthetic files + deterministic fixture host/SHA helpers.
# No user executable, GPU, Wine or real runtime launched or touched.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
touch "$tmp/X2.EXE" "$tmp/d3d11.dll" "$tmp/d3d10core.dll" "$tmp/DXP.EXE"
test_arch=x86_64 test_arm=0 test_trans=0 test_vendor=GenuineIntel
test_exe_sha="$sha" test_d11="$d11" test_d10="$d10"
ad26_depth_transition_host_profile() {
    arch="$test_arch" arm64="$test_arm" translated="$test_trans" vendor="$test_vendor"
}
sha256_of() {
    case "${1##*/}" in X2.EXE) echo "$test_exe_sha";; d3d11.dll) echo "$test_d11";; d3d10core.dll) echo "$test_d10";; *) return 1;; esac
}
say() { :; }
warn() { :; }
expect_off() {
    export DXVK_AD26_VIA_SEMANTIC_SPLIT=1 DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT=1
    ad26_depth_transition_configure "$1"
    [ -z "${DXVK_AD26_VIA_SEMANTIC_SPLIT+x}" ]
    [ -z "${DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT+x}" ]
}
unset AD26_AMD_VIA_SPLIT
ad26_depth_transition_configure "$tmp/X2.EXE"
[ "${DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT-}" = 1 ]
AD26_AMD_VIA_SPLIT=0; expect_off "$tmp/X2.EXE"
AD26_AMD_VIA_SPLIT=1; ad26_depth_transition_configure "$tmp/X2.EXE"
[ "${DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT-}" = 1 ]
AD26_AMD_VIA_SPLIT=''; expect_off "$tmp/X2.EXE"
unset AD26_AMD_VIA_SPLIT
expect_off "$tmp/DXP.EXE"
test_arch=arm64; expect_off "$tmp/X2.EXE"; test_arch=x86_64
test_arm=1; expect_off "$tmp/X2.EXE"; test_arm=0
test_trans=1; expect_off "$tmp/X2.EXE"; test_trans=0
test_vendor=AuthenticAMD; expect_off "$tmp/X2.EXE"; test_vendor=GenuineIntel
AD26_RENDERER=dxmt; expect_off "$tmp/X2.EXE"; AD26_RENDERER=dxvk
test_exe_sha=unknown; expect_off "$tmp/X2.EXE"; test_exe_sha="$sha"
test_d11=unknown; expect_off "$tmp/X2.EXE"; test_d11="$d11"
test_d10=unknown; expect_off "$tmp/X2.EXE"; test_d10="$d10"
mv "$tmp/d3d10core.dll" "$tmp/original"; expect_off "$tmp/X2.EXE"
ln -s "$tmp/original" "$tmp/d3d10core.dll"; expect_off "$tmp/X2.EXE"
rm "$tmp/d3d10core.dll"; mv "$tmp/original" "$tmp/d3d10core.dll"
mkdir "$tmp/.altium-dxvk-pair-transaction"; expect_off "$tmp/X2.EXE"; rmdir "$tmp/.altium-dxvk-pair-transaction"
ad26_depth_transition_configure "$tmp/X2.EXE"
[ "${DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT-}" = 1 ]
# Exact config precedence: environment zero remains zero even if local
# config contains one, and local zero is never overwritten by default/one.
mkdir "$tmp/kit"; cp "$root/config.sh" "$tmp/kit/config.sh"
sed -n '/^ad26_external_via_off=0;/,/^unset ad26_external_via_off/p' "$root/altium-wine.sh" > "$tmp/config-scope.sh"
KIT_DIR="$tmp/kit"
echo AD26_AMD_VIA_SPLIT=1 > "$KIT_DIR/config.local.sh"
AD26_AMD_VIA_SPLIT=0; . "$tmp/config-scope.sh"; [ "$AD26_AMD_VIA_SPLIT" = 0 ]
echo AD26_AMD_VIA_SPLIT=0 > "$KIT_DIR/config.local.sh"
AD26_AMD_VIA_SPLIT=1; . "$tmp/config-scope.sh"; [ "$AD26_AMD_VIA_SPLIT" = 0 ]
unset AD26_AMD_VIA_SPLIT; . "$tmp/config-scope.sh"; [ "$AD26_AMD_VIA_SPLIT" = 0 ]
rm "$KIT_DIR/config.local.sh"; unset AD26_AMD_VIA_SPLIT; . "$tmp/config-scope.sh"; [ "$AD26_AMD_VIA_SPLIT" = 1 ]
echo 'PASS default eligible, environment/local opt-out, host/editor/renderer/module/symlink/journal fallback checks'
