# Source-only verification for exact macOS Open and qualified PCB Save payload.
# A future helper or PE needs new review; no runtime digest override.
# RC8 exact PCB new-target Save gate; other platforms preserve stock Save.
ad_native_open_pe_sha=082cdaa67e041b5bf53e504028bea702dcedd7e65cb8b2cc9c01ab335294fabb
ad_native_open_shell_sha=ddedf74d1c1bbccfe384521f43bc504b420dcf35bbe80be71a3f3de9a26a8d09
ad_native_open_stock_shell_sha=cc83ddebec22d7a2daa66ca46484d2f91c730ec13f4fa818229e8b44bf43b5ab
ad_native_open_stock_pe_sha=2ea443c0e6d87365a5c20f7ce8f31644441e8914a06d3a4fd453e9256741193f
ad_native_open_cli_sha=7907b3adaca45098a3bbbb4cf76553c543446924fd826224bad5f09b368aee54
ad_native_open_app_sha=065d769d3fd7809ba8e17338e247560b93479b2a44c7921ecfecd7bed7d3ca91
ad_native_open_plist_sha=43065cc730102ad368ad16c863ce1dc0df98292135a48db119225773cb6e537e
ad_native_open_signature_resources_sha=6686de10a28a2fe11b36cbb86dcbacc827cfc4ea116b4dabf1845e5aee629e9b
ad_native_open_source_sha=c66e2090343dcd727f7f7fd2f87ee0bfb0b118790c1d745ab7b8a4c3a4197f2f
ad_native_open_hash_matches() {
    [ -f "$1" ] && [ ! -L "$1" ] &&
        [ "$(shasum -a 256 < "$1" | cut -d ' ' -f 1)" = "$2" ]
}
ad_native_open_verify_helper() {
    local dir="$1" app="$1/Altium Native File Picker.app"
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ -d "$app" ] && [ ! -L "$app" ] &&
        [ -f "$app/Contents/Info.plist" ] && [ ! -L "$app/Contents/Info.plist" ] &&
        [ -x "$dir/ad-native-picker" ] && [ -x "$app/Contents/MacOS/ad-native-picker" ] &&
        ad_native_open_hash_matches "$dir/ad-native-picker" "$ad_native_open_cli_sha" &&
        ad_native_open_hash_matches "$app/Contents/MacOS/ad-native-picker" "$ad_native_open_app_sha" &&
        ad_native_open_hash_matches "$app/Contents/Info.plist" "$ad_native_open_plist_sha" &&
        ad_native_open_hash_matches "$app/Contents/_CodeSignature/CodeResources" "$ad_native_open_signature_resources_sha" &&
        [ "$(find "$app" -type l -print -quit)" = "" ] &&
        [ "$(find "$app" -type f | wc -l | tr -d ' ')" = 3 ] &&
        [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null)" = local.altium-wine.native-file-picker ] &&
        /usr/bin/codesign --verify --strict "$dir/ad-native-picker" 2>/dev/null &&
        /usr/bin/codesign --verify --deep --strict "$app" 2>/dev/null
}
ad_native_open_verify_payload() {
    ad_native_open_hash_matches "$1" "$ad_native_open_pe_sha" &&
        ad_native_open_hash_matches "$2" "$ad_native_open_shell_sha" &&
        ad_native_open_verify_helper "$3"
}

# Exact genuine Intel host admission; all inputs explicit for pure policy tests.
ad_native_open_editor_sha=03fe9e6b4bc135b0854e632ebd7e2a183183e4c2744cd6ec2f315a960707841d
ad_native_open_profile_admitted() {
    ad_native_open_lazy_admitted "$1" "$2" "$3" "$4" "$5" &&
        [[ "$6" =~ ^[0-9]+$ ]] && [ "$6" -ge 15 ] &&
        [ "$7" = "$ad_native_open_editor_sha" ]
}

# Shared host gate; optional sysctl names may be absent on actual Intel.
ad_native_open_lazy_admitted() {
    [ "$1" = 1 ] && [ "$2" = x86_64 ] && [ "$3" = GenuineIntel ] &&
        [ "$4" != 1 ] && [ "$5" != 1 ]
}

# Separate validated native Open scope only for the exact Apple Silicon profile.
# The published Intel policy above stays untouched. No lazy Desktop flag is
# enabled on ARM until an independent stock fallback qualification passes.
ad_native_open_arm_review_admitted() {
    [ "$1" = 1 ] && [ "$2" = 1 ] && [ "$4" = 1 ] &&
        { { [ "$3" = arm64 ] && [ "$5" = 0 ]; } ||
          { [ "$3" = x86_64 ] && [ "$5" = 1 ]; }; } &&
        [ "$6" = Mac16,12 ] && [ "$7" = 15.8.4 ] &&
        [ "$8" = "$ad_native_open_editor_sha" ]
}
ad_native_open_arm_stock_loader_sha=88c015f4db73798bfadd1b890d6f0f4d2931ef0cb2c8e7be795c765a818ddc1e
ad_native_open_arm_ntdll_sha=54a26fd0a6db794b1980917c7a89f17f44f8be787706f58c6fecc22035fc5251
ad_native_open_arm_signed_loader_sha=1f372b14c07b78e26b36a25e1d74f585860d6de59ead79e49290dd51d1ed000c
ad_native_open_arm_signed_server_sha=36c8fcbf2c65b7aff803310568c02d46d849467f951eddc1da68b77657b53644
# Read only the small canonical registry header, never arbitrary registry data.
ad_native_open_win64_header() {
    [ -f "$1" ] && [ ! -L "$1" ] &&
        [ "$(LC_ALL=C head -c 4096 "$1" | sed -n '1,32 { /^#arch=/{p;q;}; }; 32q')" = '#arch=win64' ]
}
ad_native_open_verify_arm_runtime() {
    local editor_loader="$1" editor_argv0="$2" bin="$3" prefix="$4" helper="$5" signed_server runtime
    [ -n "$editor_loader" ] && [ -n "$editor_argv0" ] && [ -d "$bin" ] && [ -d "$prefix" ] || return 1
    runtime="${bin%/bin}/lib/wine/x86_64-unix"
    signed_server="${editor_loader%/*}/wineserver"
    [ "$editor_argv0" = "$runtime/wine" ] && [ "${editor_loader##*/}" = wine ] &&
        ad_native_open_win64_header "$prefix/system.reg" &&
        ad_native_open_hash_matches "$editor_argv0" "$ad_native_open_arm_stock_loader_sha" &&
        ad_native_open_hash_matches "$runtime/ntdll.so" "$ad_native_open_arm_ntdll_sha" &&
        ad_native_open_hash_matches "$editor_loader" "$ad_native_open_arm_signed_loader_sha" &&
        ad_native_open_hash_matches "$signed_server" "$ad_native_open_arm_signed_server_sha" &&
        ad_native_open_hash_matches "$bin/wineserver" "$ad_native_open_arm_signed_server_sha" &&
        [ -L "$bin/altium-wineserver" ] && [ "$(readlink "$bin/altium-wineserver")" = "$signed_server" ] &&
        [ "$(/usr/bin/lipo -archs "$editor_loader" 2>/dev/null)" = x86_64 ] &&
        [ "$(/usr/bin/lipo -archs "$signed_server" 2>/dev/null)" = x86_64 ] &&
        /usr/bin/lipo "$helper/ad-native-picker" -verify_arch arm64 x86_64 2>/dev/null &&
        /usr/bin/lipo "$helper/Altium Native File Picker.app/Contents/MacOS/ad-native-picker" -verify_arch arm64 x86_64 2>/dev/null &&
        /usr/bin/codesign --verify --strict -R='identifier "local.altium-wine.altium-designer" and certificate leaf = H"25c1f34c598bb5e88893816de78e7fb382f6d8ff"' "$editor_loader" 2>/dev/null &&
        /usr/bin/codesign --verify --strict -R='identifier "local.altium-wine.altium-designer" and certificate leaf = H"25c1f34c598bb5e88893816de78e7fb382f6d8ff"' "$signed_server" 2>/dev/null
}

# Narrow tested Intel profile for PCB Save Copy As; never infer ARM eligibility.
ad_native_pcb_save_admitted() {
    ad_native_open_lazy_admitted "$1" "$2" "$3" "$4" "$5" &&
        [ "$6" = MacPro7,1 ] && [ "$7" = 15.8.3 ] &&
        [ "$8" = "$ad_native_open_editor_sha" ]
}

# Separate default-off ARM new-target Save qualification; same exact existing Open host gate.
ad_native_pcb_save_arm_admitted() {
    [ "$1" = 1 ] && [ "$2" = 1 ] &&
        ad_native_open_arm_review_admitted "$3" "$4" "$5" "$6" "$7" "$8" "$9" "${10}"
}
