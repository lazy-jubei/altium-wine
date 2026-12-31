#!/bin/bash
# macOS Bash 3.2 synthetic fixture only, no Wine/install.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd -P)"
. "$root/tools/atomic-runtime-file.sh"
base="$(mktemp -d /tmp/aw-atomic-runtime-check.XXXXXXXX)"
trap '/bin/rm -rf -- "$base"' EXIT
umask 077
old="$base/runtime"; new="$base/module"
printf 'old payload\n' > "$old"
printf 'new payload\n' > "$new"
chmod 640 "$old"; chmod 755 "$new"
xattr -w com.example.atomic-test 'source metadata' "$new"
before="$(stat -f '%d:%i' "$old")"
exec 7< "$old"
atomic_runtime_file "$new" "$old"
after="$(stat -f '%d:%i' "$old")"
[ "$before" != "$after" ]
cmp -s "$old" "$new"
[ "$(stat -f '%Lp' "$old")" = 640 ]
[ "$(xattr -p com.example.atomic-test "$old")" = 'source metadata' ]
[ "$(cat <&7)" = 'old payload' ]
exec 7<&-
echo 'PASS: new inode, old open fd unchanged, contents/mode/xattr preserved'
atomic_runtime_file "$new" "$base/fresh" 750
[ "$(stat -f '%Lp' "$base/fresh")" = 750 ]
cmp -s "$base/fresh" "$new"
echo 'PASS: new destination explicit executable permissions'
bad_transform() { printf 'partial signed output\n' > "$1"; return 7; }
old_inode="$(stat -f '%d:%i' "$old")"
old_sha="$(shasum -a 256 "$old" | awk '{print $1}')"
if atomic_runtime_file "$new" "$old" "" bad_transform; then exit 1; fi
[ "$(stat -f '%d:%i' "$old")" = "$old_inode" ]
[ "$(shasum -a 256 "$old" | awk '{print $1}')" = "$old_sha" ]
[ -z "$(find "$base" -maxdepth 1 -name '.atomic-runtime.*' -print)" ]
echo 'PASS: transform failure preserves original inode/content, scratch removed'
if atomic_runtime_file "$base/missing" "$old"; then exit 1; fi
ln -s "$old" "$base/dest-link"
ln -s "$new" "$base/src-link"
if atomic_runtime_file "$new" "$base/dest-link"; then exit 1; fi
if atomic_runtime_file "$base/src-link" "$old"; then exit 1; fi
mkdir "$base/dest-dir"
if atomic_runtime_file "$new" "$base/dest-dir"; then exit 1; fi
[ -L "$base/dest-link" ] && [ -d "$base/dest-dir" ]
echo 'PASS: missing source, source/destination symlink, directory refused'
transform() { printf 'transformed payload\n' > "$1"; }
before="$(stat -f '%d:%i' "$old")"
exec 7< "$old"
atomic_runtime_file "$old" "$old" "" transform
[ "$before" != "$(stat -f '%d:%i' "$old")" ]
[ "$(cat <&7)" = 'new payload' ]
exec 7<&-
[ "$(cat "$old")" = 'transformed payload' ]
echo 'PASS: same-source/destination transform runs on fresh copy'
printf 'race-original\n' > "$base/race-target"
race_original="$(stat -f '%d:%i' "$base/race-target")"
replace_during_stage() {
    # Contain the synthetic race entirely inside our owned fixture.
    /bin/mv "$base/race-target" "$base/race-original"
    printf 'other owner output\n' > "$base/race-target"
}
if atomic_runtime_file "$new" "$base/race-target" "" replace_during_stage; then exit 1; fi
[ "$(stat -f '%d:%i' "$base/race-original")" = "$race_original" ]
[ "$(cat "$base/race-original")" = 'race-original' ]
[ "$(cat "$base/race-target")" = 'other owner output' ]
echo 'PASS: changed destination identity detected; neither foreign nor old file overwritten'
# Default native linker signature is sufficient to test unchanged embedded
# signature bytes, without running binaries or using a signing identity.
printf 'int main(void) {return 0;}\n' > "$base/test.c"
/usr/bin/clang "$base/test.c" -o "$base/signed-src"
/usr/bin/clang "$base/test.c" -o "$base/signed-dst"
# On Intel defaults may not supply an embedded signature. A scratch-only
# ordinary ad hoc signature lets this checker exercise preservation.
if ! codesign --verify --strict "$base/signed-src" 2>/dev/null; then
    codesign -s - "$base/signed-src"
fi
if ! codesign --verify --strict "$base/signed-dst" 2>/dev/null; then
    codesign -s - "$base/signed-dst"
fi
signed_before="$(stat -f '%d:%i' "$base/signed-dst")"
atomic_runtime_file "$base/signed-src" "$base/signed-dst" 755
[ "$signed_before" != "$(stat -f '%d:%i' "$base/signed-dst")" ]
cmp -s "$base/signed-src" "$base/signed-dst"
codesign --verify --strict "$base/signed-dst"
[ -z "$(find "$base" -maxdepth 1 -name '.atomic-runtime.*' -print)" ]
echo "PASS: exact synthetic signed Mach-O bytes and strict verification on new inode; Bash $BASH_VERSION"
