#!/bin/bash
set -eu
KIT_DIR="$(cd "$(dirname "$0")/../.." && pwd -P)"
. "$KIT_DIR/tools/ad26-webview2-watchdog.sh"
. "$KIT_DIR/tools/document-argv.sh"
t="$(mktemp -d /tmp/ad-argv-test.XXXXXXXX)"
trap 'rm -rf "$t"' EXIT
PREFIX="$t/prefix"; WORK_ROOT="$t/root"; WINE="$t/wine-mock"; export PREFIX WORK_ROOT
mkdir -p "$PREFIX/dosdevices" "$WORK_ROOT" "$t/other"
ln -s / "$PREFIX/dosdevices/z:"
cat > "$WINE" <<'MOCK'
#!/bin/bash
printf '%s\n' "$3" > "$WORK_ROOT/mock-called"
case "$3" in
 *cancel*) touch "$WORK_ROOT/.altium-stopped"; exec /bin/sleep 30 ;;
 *timeout*) exec /bin/sleep 30 ;;
 *badextra*) printf 'Q:\\valid\n\n'; exit 0 ;;
 *badunc*) printf '\\\\\n'; exit 0 ;;
 *bad*) printf 'bad\n'; exit 0 ;;
 *) printf 'Q:\\converted space.PcbDoc\r\n' ;;
esac
MOCK
chmod 700 "$WINE"
touch "$t/a space.SchDoc" "$t/colon:file" "$t/CON.txt" "$t/CONIN$" "$t/COM¹.txt" "$t/trailing." "$t/cancel" "$t/timeout" "$t/bad" "$t/badextra" "$t/badunc"
expect(){ test "$DOCUMENT_ARGV_RESULT" = "$1" || { printf 'expected %s got %s\n' "$1" "$DOCUMENT_ARGV_RESULT";exit 1; }; }
status(){ local expected="$1" r=0;shift;"$@"||r=$?;test "$r" = "$expected" || { echo "expected status $expected got $r";exit 1; }; }
document_argv_translate "$t/a space.SchDoc"; expect "Z:${t//\//\\}\\a space.SchDoc"; test ! -e "$WORK_ROOT/mock-called"
document_argv_translate 'C:\Windows\file';expect 'C:\Windows\file'
document_argv_translate '\\server\share\doc';expect '\\server\share\doc'
document_argv_translate --flag;expect --flag
document_argv_translate /nonexistent;expect /nonexistent
for name in 'colon:file' CON.txt 'CONIN$' 'COM¹.txt' trailing.;do status 1 document_argv_direct_z "$t/$name";done
status 1 document_argv_direct_z "$t/./a space.SchDoc"
# A non-root Z mapping must use the ordinary Wine lookup, not direct Z path.
rm "$PREFIX/dosdevices/z:";ln -s "$t/other" "$PREFIX/dosdevices/z:"
document_argv_translate "$t/a space.SchDoc";expect 'Q:\converted space.PcbDoc';test "$(cat "$WORK_ROOT/mock-called")" = "$t/a space.SchDoc"
status 1 document_argv_translate "$t/bad"
status 1 document_argv_translate "$t/badextra"
status 1 document_argv_translate "$t/badunc"
status 125 document_argv_translate "$t/cancel";test -e "$WORK_ROOT/.altium-stopped"
rm "$WORK_ROOT/mock-called";status 125 document_argv_translate "$t/a space.SchDoc";test ! -e "$WORK_ROOT/mock-called"
rm "$WORK_ROOT/.altium-stopped"
start=$SECONDS;status 124 document_argv_translate "$t/timeout";test "$((SECONDS-start))" -lt 24
printf 'document argv direct, preservation, custom-map fallback, malformed, stop, timeout PASS\n'
