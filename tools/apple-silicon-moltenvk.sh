# Repair only the verified invalid stock 11.16 universal MoltenVK on Apple Silicon.
# No system trust, entitlement or code-signing policy change.
moltenvk_sha256() { /usr/bin/shasum -a 256 < "$1" | /usr/bin/awk '{print $1}'; }
sign_stock_moltenvk() {
    [ "$(moltenvk_sha256 "$1")" = aac02fea75b00aa23fca5af9c19fc0d4b2e0f12dc0f78b3bee57b7b67fa5b61b ] || return 1
    /usr/bin/codesign --force --sign - --timestamp=none --identifier libMoltenVK.dylib "$1" || return 1
    /usr/bin/codesign --verify --strict --all-architectures "$1" || return 1
    [ "$(moltenvk_sha256 "$1")" = db19a16e99f26185e3bf115ef32f5c0ea4efa798463ec2a246f4e05474f89177 ]
}
prepare_stock_moltenvk() {
    local src="$1" dest="$2"
    [ "$(/usr/sbin/sysctl -in hw.optional.arm64 2>/dev/null)" = 1 ] || return 0
    [ -f "$src" ] && [ ! -L "$src" ] && [ -f "$dest" ] && [ ! -L "$dest" ] || return 1
    if [ "$(moltenvk_sha256 "$src")" = aac02fea75b00aa23fca5af9c19fc0d4b2e0f12dc0f78b3bee57b7b67fa5b61b ]; then
        atomic_runtime_file "$src" "$dest" "" sign_stock_moltenvk
    else
        /usr/bin/codesign --verify --strict --all-architectures "$dest"
    fi
}
