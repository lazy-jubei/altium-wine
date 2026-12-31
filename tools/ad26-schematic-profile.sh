# Source-only policy; default-on only for the verified launcher profile.
# Exact Altium Designer 26.12.2.9 X2.EXE used in Intel/DXVK review.
readonly AD26_SCHEMATIC_PROFILE_SHA256=03fe9e6b4bc135b0854e632ebd7e2a183183e4c2744cd6ec2f315a960707841d
# Private review driver retains the exact production-shaped schematic source and objects.
# Older/custom review drivers may interpret raw flags differently.
readonly AD26_SCHEMATIC_WINEMAC_SHA256=18ebd90568fea0b9eb135a7de41e8fac92497e801bc1530dd56d15c0ea4d4c8a
ad26_schematic_profile_allowed() { # setting, arch, arm64, translated, vendor, renderer, readback, latch, exe sha, driver sha
    [ "$#" = 10 ] && [ "$1" = 1 ] && [ "$2" = x86_64 ] &&
        { [ -z "$3" ] || [ "$3" = 0 ]; } &&
        { [ -z "$4" ] || [ "$4" = 0 ]; } &&
        [ "$5" = GenuineIntel ] && [ "$6" = dxvk ] &&
        { [ -z "$7" ] || [ "$7" = 0 ]; } &&
        { [ -z "$8" ] || [ "$8" = 0 ]; } &&
        [ "$9" = "$AD26_SCHEMATIC_PROFILE_SHA256" ] &&
        [ "${10-}" = "$AD26_SCHEMATIC_WINEMAC_SHA256" ]
}
ad26_schematic_profile_clear() {
    unset AD26_GDI_TILE AD26_VISUAL_BINDER_CONTINUITY AD26_TILE_CONTINUITY_COEXISTENCE         AD26_VISUAL_CONTINUITY_RELEASE_PROFILE AD26_HANDOFF_LAYER_TRACE         AD26_HANDOFF_CLIENT_TRACE AD26_HANDOFF_LAYER_TRACE_TRIGGER
}
# Writes the caller's Bash-local host variables; exact system queries fail
# closed and the pure configure test can supply fixture metadata.
ad26_schematic_profile_host() {
    arch="$(/usr/bin/uname -m)" || return 1
    arm64="$(/usr/sbin/sysctl -in hw.optional.arm64)" || return 1
    translated="$(/usr/sbin/sysctl -in sysctl.proc_translated)" || return 1
    vendor="$(/usr/sbin/sysctl -n machdep.cpu.vendor 2>/dev/null)" || return 1
}
ad26_schematic_profile_configure() {
    ad26_schematic_profile_clear
    [ "${AD26_SCHEMATIC_IMPROVEMENTS-1}" = 1 ] || return 0
    local exe="$1" arch arm64 translated vendor sha driver driver_sha
    case "${exe##*/}" in X2.EXE|x2.exe) ;; *) return 0;; esac
    [ -f "$exe" ] && [ ! -L "$exe" ] || return 0
    ad26_schematic_profile_host || return 0
    sha="$(sha256_of "$exe")" || return 0
    # Reject non-native Intel and conflicting rendering modes before reading
    # the native driver. A default request on another platform stays quiet.
    ad26_schematic_profile_allowed "${AD26_SCHEMATIC_IMPROVEMENTS-1}" "$arch" "$arm64" "$translated" \
        "$vendor" "${AD26_RENDERER:-dxvk}" "${WINE_MAC_GDI_READBACK:-0}" "${WINE_MAC_HANDOFF_LATCH:-0}" \
        "$sha" "$AD26_SCHEMATIC_WINEMAC_SHA256" || return 0
    [ -n "${WINE_BIN_DIR:-}" ] || return 0
    driver="${WINE_BIN_DIR%/bin}/lib/wine/x86_64-unix/winemac.so"
    [ -f "$driver" ] && [ ! -L "$driver" ] || return 0
    driver_sha="$(sha256_of "$driver")" || return 0
    if ad26_schematic_profile_allowed "${AD26_SCHEMATIC_IMPROVEMENTS-1}" "$arch" "$arm64" "$translated" \
        "$vendor" "${AD26_RENDERER:-dxvk}" "${WINE_MAC_GDI_READBACK:-0}" "${WINE_MAC_HANDOFF_LATCH:-0}" \
        "$sha" "$driver_sha"; then
        export AD26_GDI_TILE=1 AD26_VISUAL_BINDER_CONTINUITY=1 AD26_TILE_CONTINUITY_COEXISTENCE=1
        export AD26_VISUAL_CONTINUITY_RELEASE_PROFILE="$AD26_SCHEMATIC_PROFILE_SHA256"
        say "Using verified AD26 Intel/DXVK schematic improvements"
    fi
    return 0
}
