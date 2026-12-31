#!/bin/bash
# The caller holds the editor launch lock. Only stock macOS Bash/utilities
# are required. Atomic rename is per-file, not a two-file atomic primitive.
# A retained journal prevents subsequent kit launches after interruption.

ad26_pair_error() { printf 'DXVK pair update refused: %s\n' "$*" >&2; return 1; }
ad26_pair_exists() { [ -e "$1" ] || [ -L "$1" ]; }
ad26_pair_regular() {
    [ -f "$1" ] && [ ! -L "$1" ] &&
        [ "$(/usr/bin/stat -f %l "$1")" = "$2" ]
}
ad26_pair_id() { /usr/bin/stat -f '%d:%i' "$1"; }
ad26_pair_hash() {
    local value
    # stdin avoids shasum filename escaping and ambiguous paths.
    value="$(/usr/bin/shasum -a 256 < "$1")" || return 1
    value="${value%% *}"
    [[ "$value" =~ ^[0-9a-f]{64}$ ]] || return 1
    printf '%s\n' "$value"
}
ad26_pair_current() { # path, original identity, link count, hash
    ad26_pair_regular "$1" "$3" &&
        [ "$(ad26_pair_id "$1")" = "$2" ] &&
        [ "$(ad26_pair_hash "$1")" = "$4" ]
}
ad26_pair_idle() {
    local path output status=0 paths=()
    for path in "$@"; do
        if ad26_pair_exists "$path"; then paths+=("$path"); fi
    done
    [ "${#paths[@]}" -ne 0 ] || return 0
    output="$(/usr/sbin/lsof -t "${paths[@]}" 2>&1)" || status=$?
    [ "$status" = 1 ] && [ -z "$output" ] ||
        ad26_pair_error "Close Altium before changing its renderer (in-use or unverifiable DLL)."
}
# These functions also provide deterministic fault-injection seams when the
# file is sourced by tests; the executable uses the fixed system utilities.
ad26_pair_replace() { /bin/mv -f "$1" "$2"; }
ad26_pair_copy() { /bin/cp -p "$1" "$2"; }
ad26_pair_cleanup() {
    local item f
    # Do not recursively delete or discard backups if unexpected entries exist.
    for item in "$journal"/*; do
        [ -e "$item" ] || [ -L "$item" ] || continue
        case "${item##*/}" in
            pair.txt|commit-ready|d3d11.dll.new|d3d11.dll.original|d3d11.dll.absent|d3d10core.dll.new|d3d10core.dll.original|d3d10core.dll.absent)
                [ -f "$item" ] && [ ! -L "$item" ] || return 1 ;;
            *) return 1 ;;
        esac
    done
    for f in "${names[@]}"; do
        /bin/rm -f "$journal/$f.new" "$journal/$f.original" "$journal/$f.absent" || return 1
    done
    /bin/rm -f "$journal/pair.txt" "$journal/commit-ready" || return 1
    /bin/rmdir "$journal"
}
ad26_pair_rollback() {
    local i f path backup links need_restore=0
    # First prove *both* destinations safe to recover. The commit-ready marker
    # means backups and staged incoming bytes were verified before any rename.
    for i in 0 1; do
        f="${names[i]}"; path="$dest/$f"; backup="$journal/$f.original"
        if [ "${oldhash[i]}" = ABSENT ]; then
            if ad26_pair_exists "$path"; then
                [ -f "$journal/commit-ready" ] && [ "${changed[i]}" = 1 ] &&
                    ! ad26_pair_exists "$journal/$f.new" &&
                    [ -f "$journal/$f.absent" ] && ad26_pair_regular "$path" 1 &&
                    [ "$(ad26_pair_hash "$path")" = "${newhash[i]}" ] || return 1
                need_restore=1
            fi
        else
            links=1; ad26_pair_exists "$backup" && links=2
            if ad26_pair_current "$path" "${oldid[i]}" "$links" "${oldhash[i]}"; then
                if [ "$links" = 2 ]; then
                    ad26_pair_current "$backup" "${oldid[i]}" 2 "${oldhash[i]}" || return 1
                fi
            else
                [ -f "$journal/commit-ready" ] && [ "${changed[i]}" = 1 ] &&
                    ! ad26_pair_exists "$journal/$f.new" &&
                    ad26_pair_current "$backup" "${oldid[i]}" 1 "${oldhash[i]}" &&
                    ad26_pair_regular "$path" 1 &&
                    [ "$(ad26_pair_hash "$path")" = "${newhash[i]}" ] || return 1
                need_restore=1
            fi
        fi
    done
    # A newly opened DLL must never be replaced during rollback. No-op cleanup
    # after an earlier busy refusal does not change either destination.
    if [ "$need_restore" = 1 ]; then
        ad26_pair_idle "$dest/${names[0]}" "$dest/${names[1]}" || return 1
    fi
    # Recover in reverse order, retaining exact original inodes.
    for i in 1 0; do
        f="${names[i]}"; path="$dest/$f"; backup="$journal/$f.original"
        if [ "${oldhash[i]}" = ABSENT ]; then
            if ad26_pair_exists "$path"; then
                ad26_pair_regular "$path" 1 &&
                    [ "$(ad26_pair_hash "$path")" = "${newhash[i]}" ] &&
                    /bin/rm "$path" || return 1
            fi
        else
            links=1; ad26_pair_exists "$backup" && links=2
            if ! ad26_pair_current "$path" "${oldid[i]}" "$links" "${oldhash[i]}"; then
                ad26_pair_current "$backup" "${oldid[i]}" 1 "${oldhash[i]}" &&
                    ad26_pair_regular "$path" 1 &&
                    [ "$(ad26_pair_hash "$path")" = "${newhash[i]}" ] &&
                    ad26_pair_replace "$backup" "$path" || return 1
            fi
        fi
    done
    for i in 0 1; do
        f="${names[i]}"; path="$dest/$f"; backup="$journal/$f.original"
        if [ "${oldhash[i]}" = ABSENT ]; then
            ! ad26_pair_exists "$path" || return 1
        else
            links=1; ad26_pair_exists "$backup" && links=2
            ad26_pair_current "$path" "${oldid[i]}" "$links" "${oldhash[i]}" || return 1
        fi
    done
}
ad26_pair_finish() {
    local rc="$1"
    trap - EXIT
    # Avoid nested cleanup if interrupted during rollback; a retained journal
    # is safer than resuming after another signal.
    trap 'exit 1' HUP INT TERM
    if [ "$committed" != 1 ] && ! ad26_pair_rollback; then
        ad26_pair_error "rollback incomplete; retained $journal"
        exit 1
    fi
    if ! ad26_pair_cleanup; then
        ad26_pair_error "transaction cleanup incomplete; retained $journal"
        exit 1
    fi
    if [ "$committed" = 1 ]; then
        printf 'Installed verified DXVK d3d11/d3d10core pair for Altium\n'
    fi
    exit "$rc"
}
ad26_pair_install() (
    set -u
    shopt -s nullglob dotglob
    [ "$#" = 2 ] || { ad26_pair_error "Usage: install-ad26-dxvk-pair.sh SOURCE DEST"; return 1; }
    # All state is private to this subshell, but deliberately not function-local:
    # Bash unwinds local scopes before an EXIT trap triggered by nested exit.
    names=(d3d11.dll d3d10core.dll); oldhash=(); oldid=(); newhash=(); changed=()
    modified=0; committed=0
    source="$(cd -P -- "$1" && pwd -P)" || return 1
    dest="$(cd -P -- "$2" && pwd -P)" || return 1
    journal="$dest/.altium-dxvk-pair-transaction"
    if ad26_pair_exists "$journal"; then
        ad26_pair_error "Interrupted DXVK pair update: inspect $journal before launching"; return 1
    fi
    for i in 0 1; do
        f="${names[i]}"; path="$dest/$f"
        ad26_pair_regular "$source/$f" 1 ||
            { ad26_pair_error "Missing, non-regular or multiply-linked source DLL: $f"; return 1; }
        newhash[i]="$(ad26_pair_hash "$source/$f")" || return 1
        if ad26_pair_exists "$path"; then
            ad26_pair_regular "$path" 1 ||
                { ad26_pair_error "Non-regular or multiply-linked destination DLL: $f"; return 1; }
            oldid[i]="$(ad26_pair_id "$path")" || return 1
            oldhash[i]="$(ad26_pair_hash "$path")" || return 1
        else
            oldid[i]=''; oldhash[i]=ABSENT
        fi
        changed[i]=0
        if [ "${oldhash[i]}" != "${newhash[i]}" ]; then changed[i]=1; modified=1; fi
    done
    manifesto="$source/SHA256SUMS"
    if ad26_pair_exists "$manifesto"; then
        ad26_pair_regular "$manifesto" 1 ||
            { ad26_pair_error "Non-regular or multiply-linked pair manifest"; return 1; }
        expected="$(printf '%s  %s\n' "${newhash[0]}" "${names[0]}" "${newhash[1]}" "${names[1]}" | LC_ALL=C /usr/bin/sort)" || return 1
        actual="$(LC_ALL=C /usr/bin/sort "$manifesto")" || return 1
        [ "$expected" = "$actual" ] ||
            { ad26_pair_error "Malformed pair manifest or renderer checksum mismatch"; return 1; }
    fi
    [ "$modified" = 1 ] || return 0
    ad26_pair_idle "$dest/${names[0]}" "$dest/${names[1]}" || return 1
    /bin/mkdir -m 700 "$journal" || { ad26_pair_error "Cannot reserve renderer transaction"; return 1; }
    trap 'ad26_pair_finish "$?"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    {
        printf 'file\toriginal_sha256_or_ABSENT\tincoming_sha256\tchange\n'
        for i in 0 1; do
            printf '%s\t%s\t%s\t%s\n' "${names[i]}" "${oldhash[i]}" "${newhash[i]}" "${changed[i]}"
        done
    } > "$journal/pair.txt" || return 1
    for i in 0 1; do
        [ "${changed[i]}" = 1 ] || continue
        f="${names[i]}"; path="$dest/$f"
        ad26_pair_regular "$source/$f" 1 &&
            ad26_pair_copy "$source/$f" "$journal/$f.new" &&
            ad26_pair_regular "$journal/$f.new" 1 &&
            [ "$(ad26_pair_hash "$journal/$f.new")" = "${newhash[i]}" ] ||
                { ad26_pair_error "Staged renderer checksum mismatch: $f"; return 1; }
        if [ "${oldhash[i]}" = ABSENT ]; then
            ! ad26_pair_exists "$path" && : > "$journal/$f.absent" || return 1
        else
            ad26_pair_current "$path" "${oldid[i]}" 1 "${oldhash[i]}" &&
                /bin/ln "$path" "$journal/$f.original" || return 1
        fi
    done
    ad26_pair_idle "$dest/${names[0]}" "$dest/${names[1]}" || return 1
    for i in 0 1; do
        f="${names[i]}"; path="$dest/$f"
        if [ "${oldhash[i]}" = ABSENT ]; then
            ! ad26_pair_exists "$path" || return 1
        else
            links=1; [ "${changed[i]}" = 1 ] && links=2
            ad26_pair_current "$path" "${oldid[i]}" "$links" "${oldhash[i]}" || return 1
            if [ "${changed[i]}" = 1 ]; then
                ad26_pair_current "$journal/$f.original" "${oldid[i]}" 2 "${oldhash[i]}" || return 1
            fi
        fi
    done
    : > "$journal/commit-ready" || return 1
    for i in 0 1; do
        [ "${changed[i]}" = 1 ] || continue
        f="${names[i]}"; path="$dest/$f"
        # Recheck destinations immediately before each rename.
        if [ "${oldhash[i]}" = ABSENT ]; then
            ! ad26_pair_exists "$path" || return 1
        else
            ad26_pair_current "$path" "${oldid[i]}" 2 "${oldhash[i]}" || return 1
        fi
        ad26_pair_regular "$journal/$f.new" 1 &&
            [ "$(ad26_pair_hash "$journal/$f.new")" = "${newhash[i]}" ] &&
            ad26_pair_replace "$journal/$f.new" "$path" ||
                { ad26_pair_error "Cannot replace renderer DLL: $f"; return 1; }
    done
    for i in 0 1; do
        f="${names[i]}"; path="$dest/$f"
        ad26_pair_regular "$path" 1 &&
            [ "$(ad26_pair_hash "$path")" = "${newhash[i]}" ] ||
                { ad26_pair_error "Installed renderer verification failed: $f"; return 1; }
    done
    committed=1
    return 0
)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    ad26_pair_install "$@"
fi
