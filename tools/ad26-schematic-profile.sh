# Source-only policy; public opt-in and verified launcher profile.
# Exact Altium Designer 26.12.2.9 X2.EXE used in Intel/DXVK review.
readonly AD26_SCHEMATIC_PROFILE_SHA256=03fe9e6b4bc135b0854e632ebd7e2a183183e4c2744cd6ec2f315a960707841d
ad26_schematic_profile_allowed() { # opt-in, arch, arm64, translated, vendor, renderer, readback, latch, sha
    [ "$1" = 1 ] && [ "$2" = x86_64 ] &&
        { [ -z "$3" ] || [ "$3" = 0 ]; } &&
        { [ -z "$4" ] || [ "$4" = 0 ]; } &&
        [ "$5" = GenuineIntel ] && [ "$6" = dxvk ] &&
        { [ -z "$7" ] || [ "$7" = 0 ]; } &&
        { [ -z "$8" ] || [ "$8" = 0 ]; } &&
        [ "$9" = "$AD26_SCHEMATIC_PROFILE_SHA256" ]
}
ad26_schematic_profile_clear() {
    unset AD26_GDI_TILE AD26_VISUAL_BINDER_CONTINUITY AD26_TILE_CONTINUITY_COEXISTENCE         AD26_VISUAL_CONTINUITY_RELEASE_PROFILE AD26_HANDOFF_LAYER_TRACE         AD26_HANDOFF_CLIENT_TRACE AD26_HANDOFF_LAYER_TRACE_TRIGGER
}
ad26_schematic_profile_configure() {
    ad26_schematic_profile_clear
    [ "${AD26_SCHEMATIC_IMPROVEMENTS:-0}" = 1 ] || return 0
    local exe="$1" arch arm64 translated vendor sha
    case "${exe##*/}" in X2.EXE|x2.exe) ;; *) return 0;; esac
    [ -f "$exe" ] && [ ! -L "$exe" ] || return 0
    arch="$(/usr/bin/uname -m)" || return 0
    arm64="$(/usr/sbin/sysctl -in hw.optional.arm64)" || return 0
    translated="$(/usr/sbin/sysctl -in sysctl.proc_translated)" || return 0
    vendor="$(/usr/sbin/sysctl -n machdep.cpu.vendor 2>/dev/null)" || return 0
    sha="$(sha256_of "$exe")" || return 0
    if ad26_schematic_profile_allowed "${AD26_SCHEMATIC_IMPROVEMENTS:-0}" "$arch" "$arm64" "$translated"         "$vendor" "${AD26_RENDERER:-dxvk}" "${WINE_MAC_GDI_READBACK:-0}" "${WINE_MAC_HANDOFF_LATCH:-0}" "$sha"; then
        export AD26_GDI_TILE=1 AD26_VISUAL_BINDER_CONTINUITY=1 AD26_TILE_CONTINUITY_COEXISTENCE=1
        export AD26_VISUAL_CONTINUITY_RELEASE_PROFILE="$AD26_SCHEMATIC_PROFILE_SHA256"
        say "Using verified AD26 Intel/DXVK schematic improvements"
    else
        warn "AD26 schematic improvements are opt-in and restricted to the verified Intel/DXVK editor profile."
    fi
    return 0
}
