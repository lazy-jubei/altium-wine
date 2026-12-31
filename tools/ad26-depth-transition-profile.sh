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

# A no-op must not require developer tools on ordinary already-matched clients.
# macOS stat -f %l returns the hard-link count (reject symlinks separately).
ad26_dxvk_pair_unchanged() { # source, destination
    local source="$1" dest="$2" f manifest actual expected
    if [ -e "$dest/.altium-dxvk-pair-transaction" ] ||
       [ -L "$dest/.altium-dxvk-pair-transaction" ]; then
        return 1
    fi
    for f in d3d11.dll d3d10core.dll; do
        [ -f "$source/$f" ] && [ ! -L "$source/$f" ] &&
        [ -f "$dest/$f" ] && [ ! -L "$dest/$f" ] &&
        [ "$(/usr/bin/stat -f %l "$source/$f")" = 1 ] &&
        [ "$(/usr/bin/stat -f %l "$dest/$f")" = 1 ] &&
        cmp -s "$source/$f" "$dest/$f" || return 1
    done
    manifest="$source/SHA256SUMS"
    if [ -e "$manifest" ] || [ -L "$manifest" ]; then
        [ -f "$manifest" ] && [ ! -L "$manifest" ] &&
        [ "$(/usr/bin/stat -f %l "$manifest")" = 1 ] || return 1
        # Compare exact complete manifest; never execute arbitrary paths from it.
        expected="$(set -o pipefail; cd "$source" && shasum -a 256 d3d11.dll d3d10core.dll | LC_ALL=C sort)" || return 1
        actual="$(LC_ALL=C sort "$manifest")" || return 1
        [ -n "$expected" ] && [ "$expected" = "$actual" ] || return 1
    fi
    return 0
}
ad26_dxvk_pair_python() {
    # Do not invoke Apple's Python shim unless developer tools are installed.
    local candidate
    if /usr/bin/xcode-select -p >/dev/null 2>&1 && [ -x /usr/bin/python3 ]; then
        printf '%s\n' /usr/bin/python3
        return 0
    fi
    for candidate in /opt/homebrew/bin/python3 /usr/local/bin/python3 /opt/local/bin/python3; do
        if [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}
