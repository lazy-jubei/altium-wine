#!/bin/bash
# Pure RC3 launch policy test: synthetic files and stub host/hash probes only.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
. "$root/tools/ad26-schematic-profile.sh"
unset AD26_SCHEMATIC_IMPROVEMENTS
. "$root/config.sh"
[ "$AD26_SCHEMATIC_IMPROVEMENTS" = 1 ]
sha="$AD26_SCHEMATIC_PROFILE_SHA256"
driver_sha="$AD26_SCHEMATIC_WINEMAC_SHA256"
ad26_schematic_profile_allowed 1 x86_64 0 0 GenuineIntel dxvk 0 0 "$sha" "$driver_sha"
ad26_schematic_profile_allowed 1 x86_64 '' '' GenuineIntel dxvk '' '' "$sha" "$driver_sha"
deny() {
    if ad26_schematic_profile_allowed "$@"; then
        echo "Unexpected schematic admission: $*" >&2
        exit 1
    fi
}
deny 0 x86_64 0 0 GenuineIntel dxvk 0 0 "$sha" "$driver_sha"
deny '' x86_64 0 0 GenuineIntel dxvk 0 0 "$sha" "$driver_sha"
deny auto x86_64 0 0 GenuineIntel dxvk 0 0 "$sha" "$driver_sha"
deny 1 arm64 1 0 GenuineIntel dxvk 0 0 "$sha" "$driver_sha"
deny 1 x86_64 1 1 GenuineIntel dxvk 0 0 "$sha" "$driver_sha"
deny 1 x86_64 0 1 GenuineIntel dxvk 0 0 "$sha" "$driver_sha"
deny 1 x86_64 0 0 AuthenticAMD dxvk 0 0 "$sha" "$driver_sha"
deny 1 x86_64 0 0 GenuineIntel dxmt 0 0 "$sha" "$driver_sha"
deny 1 x86_64 0 0 GenuineIntel dxvk 1 0 "$sha" "$driver_sha"
deny 1 x86_64 0 0 GenuineIntel dxvk 0 1 "$sha" "$driver_sha"
deny 1 x86_64 0 0 GenuineIntel dxvk 0 0 unknown "$driver_sha"
deny 1 x86_64 0 0 GenuineIntel dxvk 0 0 "$sha" unknown
deny 1 x86_64 0 0 GenuineIntel dxvk 0 0 "$sha"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/runtime/bin" "$tmp/runtime/lib/wine/x86_64-unix" "$tmp/kit"
WINE_BIN_DIR="$tmp/runtime/bin"
driver="$tmp/runtime/lib/wine/x86_64-unix/winemac.so"
touch "$tmp/X2.EXE" "$tmp/DXP.EXE" "$driver"
test_arch=x86_64 test_arm=0 test_trans=0 test_vendor=GenuineIntel
test_exe_sha="$sha" test_driver_sha="$driver_sha" test_host=ok
ad26_schematic_profile_host() {
    [ "$test_host" = ok ] || return 1
    arch="$test_arch" arm64="$test_arm" translated="$test_trans" vendor="$test_vendor"
}
sha256_of() {
    case "${1##*/}" in X2.EXE) echo "$test_exe_sha";; winemac.so) echo "$test_driver_sha";; *) return 1;; esac
}
say() { :; }
expect_on() {
    ad26_schematic_profile_configure "$tmp/X2.EXE"
    [ "${AD26_GDI_TILE-}" = 1 ]
    [ "${AD26_VISUAL_BINDER_CONTINUITY-}" = 1 ]
    [ "${AD26_TILE_CONTINUITY_COEXISTENCE-}" = 1 ]
    [ "${AD26_VISUAL_CONTINUITY_RELEASE_PROFILE-}" = "$sha" ]
}
expect_off() {
    export AD26_GDI_TILE=1 AD26_VISUAL_BINDER_CONTINUITY=1 AD26_TILE_CONTINUITY_COEXISTENCE=1 AD26_VISUAL_CONTINUITY_RELEASE_PROFILE=bad
    export AD26_HANDOFF_LAYER_TRACE=1 AD26_HANDOFF_CLIENT_TRACE=1 AD26_HANDOFF_LAYER_TRACE_TRIGGER=bad
    ad26_schematic_profile_configure "$1"
    [ -z "${AD26_GDI_TILE+x}" ]
    [ -z "${AD26_VISUAL_BINDER_CONTINUITY+x}" ]
    [ -z "${AD26_TILE_CONTINUITY_COEXISTENCE+x}" ]
    [ -z "${AD26_VISUAL_CONTINUITY_RELEASE_PROFILE+x}" ]
    [ -z "${AD26_HANDOFF_LAYER_TRACE+x}" ]
    [ -z "${AD26_HANDOFF_CLIENT_TRACE+x}" ]
    [ -z "${AD26_HANDOFF_LAYER_TRACE_TRIGGER+x}" ]
}
unset AD26_SCHEMATIC_IMPROVEMENTS
expect_on
AD26_SCHEMATIC_IMPROVEMENTS=1; expect_on
AD26_SCHEMATIC_IMPROVEMENTS=0; expect_off "$tmp/X2.EXE"
AD26_SCHEMATIC_IMPROVEMENTS=''; expect_off "$tmp/X2.EXE"
AD26_SCHEMATIC_IMPROVEMENTS=auto; expect_off "$tmp/X2.EXE"
unset AD26_SCHEMATIC_IMPROVEMENTS
expect_off "$tmp/DXP.EXE"
test_arch=arm64; expect_off "$tmp/X2.EXE"; test_arch=x86_64
test_arm=1; expect_off "$tmp/X2.EXE"; test_arm=0
test_trans=1; expect_off "$tmp/X2.EXE"; test_trans=0
test_vendor=AuthenticAMD; expect_off "$tmp/X2.EXE"; test_vendor=GenuineIntel
test_host=fail; expect_off "$tmp/X2.EXE"; test_host=ok
AD26_RENDERER=dxmt; expect_off "$tmp/X2.EXE"; AD26_RENDERER=dxvk
WINE_MAC_GDI_READBACK=1; expect_off "$tmp/X2.EXE"; unset WINE_MAC_GDI_READBACK
WINE_MAC_HANDOFF_LATCH=1; expect_off "$tmp/X2.EXE"; unset WINE_MAC_HANDOFF_LATCH
test_exe_sha=unknown; expect_off "$tmp/X2.EXE"; test_exe_sha="$sha"
test_driver_sha=unknown; expect_off "$tmp/X2.EXE"; test_driver_sha="$driver_sha"
mv "$driver" "$tmp/original"; expect_off "$tmp/X2.EXE"
ln -s "$tmp/original" "$driver"; expect_off "$tmp/X2.EXE"
rm "$driver"; mv "$tmp/original" "$driver"
unset WINE_BIN_DIR; expect_off "$tmp/X2.EXE"; WINE_BIN_DIR="$tmp/runtime/bin"
expect_on
# Extract exact config sourcing precedence; user-config or environment zero
# remains off even though package default is now one.
cp "$root/config.sh" "$tmp/kit/config.sh"
sed -n '/^ad26_external_via_off=0;/,/^unset ad26_external_via_off/p' "$root/altium-wine.sh" > "$tmp/config-scope.sh"
KIT_DIR="$tmp/kit"
echo AD26_SCHEMATIC_IMPROVEMENTS=1 > "$KIT_DIR/config.local.sh"
AD26_SCHEMATIC_IMPROVEMENTS=0; . "$tmp/config-scope.sh"; [ "$AD26_SCHEMATIC_IMPROVEMENTS" = 0 ]
echo AD26_SCHEMATIC_IMPROVEMENTS=0 > "$KIT_DIR/config.local.sh"
AD26_SCHEMATIC_IMPROVEMENTS=1; . "$tmp/config-scope.sh"; [ "$AD26_SCHEMATIC_IMPROVEMENTS" = 0 ]
unset AD26_SCHEMATIC_IMPROVEMENTS; . "$tmp/config-scope.sh"; [ "$AD26_SCHEMATIC_IMPROVEMENTS" = 0 ]
rm "$KIT_DIR/config.local.sh"
unset AD26_SCHEMATIC_IMPROVEMENTS; . "$tmp/config-scope.sh"; [ "$AD26_SCHEMATIC_IMPROVEMENTS" = 1 ]
AD26_SCHEMATIC_IMPROVEMENTS=''; . "$tmp/config-scope.sh"; [ -z "$AD26_SCHEMATIC_IMPROVEMENTS" ]
echo 'PASS default eligible, explicit 0/1, exact host/editor/driver, unsupported/trace clearing and config precedence'
