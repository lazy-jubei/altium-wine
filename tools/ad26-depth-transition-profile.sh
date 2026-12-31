# The renderer also checks adapter, backend, attachment, and draw/shader state.
# Default eligibility is limited to the verified Intel AD26 and exact RC2 DXVK pair.
# Adapter/backend and exact draw-state gates remain in the renderer itself.
readonly AD26_DEPTH_D3D11_SHA256=66df2d1a7fd1ef29c14904c3add307a9b4919c9f568b184f0d48b04024ab544d
readonly AD26_DEPTH_D3D10CORE_SHA256=2ddec8f0da91c635ebb69f7c81214dd1db861fe10abdae047b91ddc7b556872d
ad26_depth_transition_clear() {
    unset DXVK_AD26_VIA_SEMANTIC_SPLIT DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT
}
ad26_depth_transition_allowed() { # setting, arch, arm64, translated, vendor, renderer, exe sha, d3d11 sha, d3d10core sha
    [ "$1" = 1 ] && [ "$2" = x86_64 ] &&
        { [ -z "$3" ] || [ "$3" = 0 ]; } &&
        { [ -z "$4" ] || [ "$4" = 0 ]; } &&
        [ "$5" = GenuineIntel ] && [ "$6" = dxvk ] &&
        [ "$7" = "$AD26_SCHEMATIC_PROFILE_SHA256" ] &&
        [ "$8" = "$AD26_DEPTH_D3D11_SHA256" ] &&
        [ "$9" = "$AD26_DEPTH_D3D10CORE_SHA256" ]
}
# Writes the caller's Bash-local host variables. The system queries stay
# exact and fail closed; this function also gives the pure policy test a seam.
ad26_depth_transition_host_profile() {
    arch="$(/usr/bin/uname -m)" || return 1
    arm64="$(/usr/sbin/sysctl -in hw.optional.arm64)" || return 1
    translated="$(/usr/sbin/sysctl -in sysctl.proc_translated)" || return 1
    vendor="$(/usr/sbin/sysctl -n machdep.cpu.vendor 2>/dev/null)" || return 1
}
ad26_depth_transition_configure() {
    ad26_depth_transition_clear
    [ "${AD26_AMD_VIA_SPLIT-1}" = 1 ] || return 0
    local exe="$1" arch arm64 translated vendor sha ad d3d11 d3d10
    case "${exe##*/}" in X2.EXE|x2.exe) ;; *) return 0;; esac
    [ -f "$exe" ] && [ ! -L "$exe" ] || return 0
    ad26_depth_transition_host_profile || return 0
    sha="$(sha256_of "$exe")" || return 0
    # Refuse non-verified profile before hashing the large renderer pair.
    [ "$arch" = x86_64 ] && { [ -z "$arm64" ] || [ "$arm64" = 0 ]; } &&
        { [ -z "$translated" ] || [ "$translated" = 0 ]; } &&
        [ "$vendor" = GenuineIntel ] && [ "${AD26_RENDERER:-dxvk}" = dxvk ] &&
        [ "$sha" = "$AD26_SCHEMATIC_PROFILE_SHA256" ] || return 0
    # install_dxvk runs before this gate. Admit only both exact installed bytes,
    # never a custom/unverified pair, symlink, or unresolved transaction.
    ad="${exe%/*}"
    [ ! -e "$ad/.altium-dxvk-pair-transaction" ] && [ ! -L "$ad/.altium-dxvk-pair-transaction" ] || return 0
    [ -f "$ad/d3d11.dll" ] && [ ! -L "$ad/d3d11.dll" ] &&
        [ -f "$ad/d3d10core.dll" ] && [ ! -L "$ad/d3d10core.dll" ] || return 0
    d3d11="$(sha256_of "$ad/d3d11.dll")" || return 0
    d3d10="$(sha256_of "$ad/d3d10core.dll")" || return 0
    if ad26_depth_transition_allowed "${AD26_AMD_VIA_SPLIT-1}" "$arch" "$arm64" "$translated" "$vendor" "${AD26_RENDERER:-dxvk}" "$sha" "$d3d11" "$d3d10"; then
        export DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT=1
        say "Using verified AMD/MoltenVK depth-state transition guard"
    fi
    return 0
}
