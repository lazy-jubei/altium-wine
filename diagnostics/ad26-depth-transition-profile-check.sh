#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
. "$root/tools/ad26-schematic-profile.sh"
. "$root/tools/ad26-depth-transition-profile.sh"
sha="$AD26_SCHEMATIC_PROFILE_SHA256"
deny() {
    if ad26_depth_transition_allowed "$@"; then
        echo "Unexpected admission: $*" >&2
        exit 1
    fi
}
ad26_depth_transition_allowed 1 x86_64 0 0 GenuineIntel dxvk "$sha"
ad26_depth_transition_allowed 1 x86_64 '' '' GenuineIntel dxvk "$sha"
deny 0 x86_64 0 0 GenuineIntel dxvk "$sha"
deny 1 arm64 1 0 GenuineIntel dxvk "$sha"
deny 1 x86_64 1 1 GenuineIntel dxvk "$sha"
deny 1 x86_64 0 1 GenuineIntel dxvk "$sha"
deny 1 x86_64 0 0 AuthenticAMD dxvk "$sha"
deny 1 x86_64 0 0 GenuineIntel dxmt "$sha"
deny 1 x86_64 0 0 GenuineIntel dxvk unknown
export DXVK_AD26_VIA_SEMANTIC_SPLIT=1 DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT=1
AD26_AMD_VIA_SPLIT=0 ad26_depth_transition_configure /nonexistent/X2.EXE
[ -z "${DXVK_AD26_VIA_SEMANTIC_SPLIT+x}" ]
[ -z "${DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT+x}" ]
export DXVK_AD26_VIA_SEMANTIC_SPLIT=1 DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT=1
AD26_AMD_VIA_SPLIT=1 ad26_depth_transition_configure /nonexistent/DXP.EXE
[ -z "${DXVK_AD26_VIA_SEMANTIC_SPLIT+x}" ]
[ -z "${DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT+x}" ]
echo 'AMD/MoltenVK launch profile policy checks passed'
# The shell no-op gate does not invoke Python, even with a complete pair manifest.
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/src" "$fixture/dst"
for f in d3d11.dll d3d10core.dll; do
    printf '%s\n' "$f" > "$fixture/src/$f"
    cp "$fixture/src/$f" "$fixture/dst/$f"
done
(cd "$fixture/src" && shasum -a 256 d3d11.dll d3d10core.dll > SHA256SUMS)
ad26_dxvk_pair_unchanged "$fixture/src" "$fixture/dst"
refuse_noop() {
    if ad26_dxvk_pair_unchanged "$fixture/src" "$fixture/dst"; then
        echo 'Unsafe no-op admission' >&2
        exit 1
    fi
}
printf '%s\n' corruption >> "$fixture/dst/d3d11.dll"
refuse_noop
cp "$fixture/src/d3d11.dll" "$fixture/dst/d3d11.dll"
printf '%s\n' invalid >> "$fixture/src/SHA256SUMS"
refuse_noop
(cd "$fixture/src" && shasum -a 256 d3d11.dll d3d10core.dll > SHA256SUMS)
mkdir "$fixture/dst/.altium-dxvk-pair-transaction"
refuse_noop
rmdir "$fixture/dst/.altium-dxvk-pair-transaction"
rm "$fixture/dst/d3d11.dll"
ln -s "$fixture/src/d3d11.dll" "$fixture/dst/d3d11.dll"
refuse_noop
echo 'DXVK shell no-op policy checks passed'
