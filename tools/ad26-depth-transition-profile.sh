# The renderer also checks adapter, backend, attachment, and draw/shader state.
# Keep the public Altium launcher opt-in limited to the verified Intel AD26 profile.
ad26_depth_transition_clear() {
    unset DXVK_AD26_VIA_SEMANTIC_SPLIT DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT
}
ad26_depth_transition_allowed() { # opt-in, arch, arm64, translated, vendor, renderer, sha
    [ "$1" = 1 ] && [ "$2" = x86_64 ] &&
        { [ -z "$3" ] || [ "$3" = 0 ]; } &&
        { [ -z "$4" ] || [ "$4" = 0 ]; } &&
        [ "$5" = GenuineIntel ] && [ "$6" = dxvk ] &&
        [ "$7" = "$AD26_SCHEMATIC_PROFILE_SHA256" ]
}
ad26_depth_transition_configure() {
    ad26_depth_transition_clear
    [ "${AD26_AMD_VIA_SPLIT:-0}" = 1 ] || return 0
    local exe="$1" arch arm64 translated vendor sha
    case "${exe##*/}" in X2.EXE|x2.exe) ;; *) return 0;; esac
    [ -f "$exe" ] && [ ! -L "$exe" ] || return 0
    arch="$(/usr/bin/uname -m)" || return 0
    arm64="$(/usr/sbin/sysctl -in hw.optional.arm64)" || return 0
    translated="$(/usr/sbin/sysctl -in sysctl.proc_translated)" || return 0
    vendor="$(/usr/sbin/sysctl -n machdep.cpu.vendor 2>/dev/null)" || return 0
    sha="$(sha256_of "$exe")" || return 0
    if ad26_depth_transition_allowed "${AD26_AMD_VIA_SPLIT:-0}" "$arch" "$arm64" "$translated" "$vendor" "${AD26_RENDERER:-dxvk}" "$sha"; then
        export DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT=1
        say "Using opt-in AMD/MoltenVK depth-state transition guard"
    else
        warn "AMD via mitigation is restricted to the verified Intel/DXVK editor profile."
    fi
    return 0
}
