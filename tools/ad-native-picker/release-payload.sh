# Source-only verification for the exact macOS Open-only release payload.
# A future helper or PE needs new review; no runtime digest override.
ad_native_open_pe_sha=8971897838043d60d4ddbb8b90cdd72aeef7f8a758e22ffcfe34855ee7ed57f9
ad_native_open_stock_pe_sha=2ea443c0e6d87365a5c20f7ce8f31644441e8914a06d3a4fd453e9256741193f
ad_native_open_cli_sha=7d3dd15c3634db29f76e71f9e9d9bdd7de6080173868ee01c825aba3aa32ee77
ad_native_open_app_sha=06cae33215a2e93b4cf838018e16a066a3e53f3dd1c6b8425d43f2d048811536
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
        ad_native_open_verify_helper "$2"
}
