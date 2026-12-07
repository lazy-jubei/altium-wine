#!/bin/bash
# Exercise install.sh's macOS uninstall against fake installations, with small real disk images
# and a stand-in for the Trash. Nothing outside BASE is touched (HOME points inside it).
#   bash diagnostics/mac-uninstall-check.sh [BASE]     (default: a new temporary folder)
set -u
repo="$(cd "$(dirname "$0")/.." && pwd)"
base="${1:-$(mktemp -d /tmp/altium-uninstall-check.XXXXXX)}"
rm -rf "$base"; mkdir -p "$base"; base="$(cd "$base" && pwd -P)"
export HOME="$base/home"; mkdir -p "$HOME/Applications" "$HOME/Library/Logs/AltiumWine"
trashdir="$base/trash"; mkdir -p "$trashdir"
cat > "$base/fake-trash" <<T
#!/bin/bash
mv "\$1" "$trashdir/"
T
chmod +x "$base/fake-trash"
export ALTIUM_TRASH_COMMAND="$base/fake-trash"

mkroot() {  # mkroot ROOT: kit + wine + a disk image with a design in it
    local r="$1"
    mkdir -p "$r/kit" "$r/wine" "$r/downloads" "$r/tools/installer.noindex/Altium Designer Installer.app/Contents"
    hdiutil create -quiet -size 20m -type SPARSEBUNDLE -fs "Case-sensitive APFS" -volname AW "$r/altium-wine.sparsebundle" >/dev/null || exit 1
    mkdir -p "$r/volume"
    hdiutil attach -quiet "$r/altium-wine.sparsebundle" -mountpoint "$r/volume" -nobrowse >/dev/null || exit 1
    mkdir -p "$r/volume/prefix/drive_c/users/Public/Documents/Altium/Projects/demo"
    touch "$r/volume/prefix/drive_c/users/Public/Documents/Altium/Projects/demo/demo.PrjPcb"
    hdiutil detach -quiet "$r/volume"
}
mklauncher() {  # mklauncher NAME ROOT
    mkdir -p "$HOME/Applications/$1.app/Contents/MacOS"
    printf 'export ALTIUM_WINE_ROOT=%s\n' "$2" > "$HOME/Applications/$1.app/Contents/MacOS/altium-wine-launcher"
}
pass=0; fail=0
check() { if eval "$2"; then echo "PASS: $1"; pass=$((pass+1)); else echo "FAIL: $1"; fail=$((fail+1)); fi; }

echo "== 1: found from the launcher, terminal --yes"
root="$base/elsewhere"; mkroot "$root"; mklauncher "Altium Designer" "$root"
out="$(cd "$base" && bash "$repo/install.sh" --uninstall --yes 2>&1)"; rc=$?
echo "$out" | tail -n 12
check "exit 0" '[ $rc = 0 ]'
check "found root from launcher" 'echo "$out" | grep -q "Found the existing installation in $root"'
check "listed the design folder" 'echo "$out" | grep -q "Documents/Altium"'
check "root trashed" '[ ! -e "$root" ] && [ -d "$trashdir/elsewhere" ]'
check "launcher trashed" '[ ! -e "$HOME/Applications/Altium Designer.app" ]'
check "logs trashed (no other install)" '[ ! -e "$HOME/Library/Logs/AltiumWine" ]'
check "image not left mounted" '! mount | grep -qF "$root/volume"'

echo "== 2: other installation keeps its launcher and the logs"
rm -rf "$trashdir"/*; mkdir -p "$HOME/Library/Logs/AltiumWine"
a="$base/a"; b="$base/b"; mkroot "$a"; mkroot "$b"
mklauncher "Altium Designer" "$a"; mklauncher "Altium Designer (Wine)" "$b"
out="$(bash "$repo/install.sh" --uninstall --yes --root "$a" 2>&1)"; rc=$?
check "exit 0" '[ $rc = 0 ]'
check "a trashed" '[ ! -e "$a" ]'
check "b kept" '[ -d "$b/altium-wine.sparsebundle" ] && [ -d "$HOME/Applications/Altium Designer (Wine).app" ]'
check "logs kept" '[ -d "$HOME/Library/Logs/AltiumWine" ]'

echo "== 3: image in use -> refuses, moves nothing"
mkdir -p "$b/volume"; hdiutil attach -quiet "$b/altium-wine.sparsebundle" -mountpoint "$b/volume" -nobrowse
( cd "$b/volume" && exec sleep 30 ) & holder=$!
sleep 1
out="$(bash "$repo/install.sh" --uninstall --yes --root "$b" 2>&1)"; rc=$?
echo "$out" | tail -n 2
check "nonzero exit" '[ $rc != 0 ]'
check "said in use" 'echo "$out" | grep -q "in use"'
check "nothing moved" '[ -d "$b/altium-wine.sparsebundle" ] && [ -d "$HOME/Applications/Altium Designer (Wine).app" ]'
kill $holder 2>/dev/null; wait $holder 2>/dev/null
hdiutil detach -quiet "$b/volume" 2>/dev/null

echo "== 5: setup window protocol: Uninstall... then Move to Trash"
out="$(printf 'uninstall\nok\n' | ALTIUM_INSTALLER_UI=app bash "$repo/install.sh" --root "$b" 2>&1)"; rc=$?
echo "$out" | grep '@@sw' | cut -c1-160
check "exit 0" '[ $rc = 0 ]'
check "welcome offers uninstall" 'echo "$out" | grep -qE "^@@sw	welcome	.*	1$"'
check "confirm page" 'echo "$out" | grep -q "@@sw	message	Move to Trash	Uninstall Altium Designer?"'
check "finished Uninstalled" 'echo "$out" | grep -q "@@sw	finished	.*	Uninstalled"'
check "b trashed" '[ ! -e "$b" ] && [ ! -e "$HOME/Applications/Altium Designer (Wine).app" ]'

echo "== 6: refuses a folder that isn't ours"
mkdir -p "$base/random"; touch "$base/random/x"
out="$(bash "$repo/install.sh" --uninstall --yes --root "$base/random" 2>&1)"; rc=$?
check "refused" '[ $rc != 0 ] && [ -f "$base/random/x" ]'

echo "passed $pass, failed $fail"
[ $fail = 0 ]
