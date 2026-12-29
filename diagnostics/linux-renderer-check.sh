#!/bin/bash
# Exercise the real launcher without starting Wine, changing a prefix or using a GPU.
set -euo pipefail
kit="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
root="$tmp/Altium Wine"
app="$root/prefix/drive_c/Program Files/Altium/AD26"
dlls="$root/kits/v1.2.3/renderers/ad26-dxvk-linux"
mkdir -p "$app" "$root/prefix/drive_c/windows/system32" "$dlls"
touch "$root/prefix/"{.altium-linux-setup,drive_c/windows/system32/kernel32.dll} "$app/X2.EXE"
for f in dxgi.dll d3d11.dll d3d10core.dll check-dxvk.exe; do echo "$f" > "$dlls/$f"; done
cat > "$tmp/wine" <<'END'
#!/bin/bash
case "$1" in
    reg) exit 1 ;;
    */check-dxvk.exe)
        echo checked >> "$ALTIUM_WINE_ROOT/checks"
        [[ $WINEDLLOVERRIDES = 'dxgi,d3d11,d3d10core=n;'* ]] || exit 1
        case "$PROBE" in
            ok) echo 'D3D11 redraw check passed' ;;
            silent) exit 0 ;;
            *) exit 2 ;;
        esac ;;
    */X2.EXE) echo "$WINEDLLOVERRIDES ${WINE_D3D_CONFIG:-}" > "$ALTIUM_WINE_ROOT/actual" ;;
    *) exit 2 ;;
esac
END
chmod +x "$tmp/wine"
run() {
    local expected="$1" probe="$2"
    shift 2
    : > "$root/actual"
    env -i PATH="$PATH" HOME="$tmp" ALTIUM_WINE_ROOT="$root" ALTIUM_WINE_BIN="$tmp/wine" \
        ALTIUM_WINE_EXE="$app/X2.EXE" ALTIUM_WINE_DXVK_DIR="$dlls" AD26_PARALLEL_MODELS=0 \
        PROBE="$probe" "$@" bash "$kit/altium-wine.sh" run > "$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
    grep -Fq "$expected" "$root/actual" || { cat "$tmp/log" "$root/actual"; exit 1; }
}
native='dxgi,d3d11,d3d10core=n,b'
builtin='dxgi,d3d11,d3d10core=b renderer=opengl'
run "$builtin" fail
[[ ! -e "$app/dxgi.dll" ]]
run "$native" ok
[[ -L "$app/dxgi.dll" ]]
run "$builtin" silent
run "$builtin" fail
run "$builtin" ok ALTIUM_WINE_RENDERER=wined3d
run 'renderer=vulkan' ok ALTIUM_WINE_RENDERER=wined3d-vulkan
run "$native" fail ALTIUM_WINE_RENDERER=dxvk
[[ $(wc -l < "$root/checks") = 4 ]]
mv "$root/kits/v1.2.3" "$root/kits/v1.2.4"
dlls="${dlls/v1.2.3/v1.2.4}"
run "$native" ok
[[ "$(readlink "$app/dxgi.dll")" = "$dlls/dxgi.dll" ]]
unlink "$app/d3d11.dll"
echo keep > "$app/d3d11.dll"
run "$builtin" ok
[[ "$(cat "$app/d3d11.dll")" = keep ]]
run "$builtin" ok ALTIUM_WINE_DXVK_DIR="$tmp/missing"
echo "PASS: Linux renderer selection, overrides, upgrades and conflicting DLLs"
