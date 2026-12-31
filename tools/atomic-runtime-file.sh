# Copy a runtime/module to a NEW inode on the destination filesystem, then
# replace by rename. Never truncate an existing signed Mach-O vnode.
# Source in Bash 3.2. This is file replacement, NOT a whole-update journal.
#
# atomic_runtime_file SOURCE DEST [MODE [TRANSFORM [ARG ...]]]
# MODE defaults to old destination permissions (cp semantics), or source
# permissions for a new file. Optional transform runs only on the fresh
# private staged copy, with its path as final argument. A transform must not
# execute the staged code, and must return success only after its own checks.
atomic_runtime_file() (
    local src="$1" dest="$2" mode="${3:-}" parent stage tmp old_id="" new_id
    shift 2
    [ $# -eq 0 ] || shift
    [ -f "$src" ] && [ ! -L "$src" ] || return 1
    parent="$(cd "$(dirname "$dest")" && pwd -P)" || return 1
    dest="$parent/$(basename "$dest")"
    [ ! -L "$dest" ] || return 1
    if [ -e "$dest" ]; then
        [ -f "$dest" ] || return 1
        old_id="$(/usr/bin/stat -f '%d:%i' "$dest")" || return 1
        [ -n "$mode" ] || mode="$(/usr/bin/stat -f '%Lp' "$dest")" || return 1
    else
        [ -n "$mode" ] || mode="$(/usr/bin/stat -f '%Lp' "$src")" || return 1
    fi
    case "$mode" in ''|*[!0-7]*) return 1 ;; esac
    # mktemp owns the sibling directory; avoid preexisting destination names.
    stage="$(/usr/bin/mktemp -d "$parent/.atomic-runtime.XXXXXXXX")" || return 1
    # Keep the expected basename so default local codesign identifiers and
    # file-format-specific patchers retain their prior naming semantics.
    tmp="$stage/$(basename "$dest")"
    trap '/bin/rm -f -- "$tmp"; /bin/rmdir -- "$stage" 2>/dev/null || true' EXIT
    trap 'exit 1' HUP INT TERM
    /usr/bin/ditto --rsrc --extattr --acl "$src" "$tmp" || return 1
    [ -f "$tmp" ] && [ ! -L "$tmp" ] && /usr/bin/cmp -s "$src" "$tmp" || return 1
    # Normal packaging transformations (including authorized signing) operate
    # only on this fresh private file, not a previously cached runtime vnode.
    if [ $# -gt 0 ]; then "$@" "$tmp" || return 1; fi
    [ -f "$tmp" ] && [ ! -L "$tmp" ] || return 1
    /bin/chmod "$mode" "$tmp" || return 1
    new_id="$(/usr/bin/stat -f '%d:%i' "$tmp")" || return 1
    [ "$new_id" != "$old_id" ] || return 1
    # Recheck the destination immediately before the same-volume rename.
    # This helper is used in caller-owned, otherwise idle staging directories.
    [ ! -L "$dest" ] || return 1
    if [ -n "$old_id" ]; then
        [ -f "$dest" ] && [ "$(/usr/bin/stat -f '%d:%i' "$dest")" = "$old_id" ] || return 1
    else
        [ ! -e "$dest" ] || return 1
    fi
    /bin/mv -f "$tmp" "$dest" || return 1
    [ "$(/usr/bin/stat -f '%d:%i' "$dest")" = "$new_id" ] || return 1
)
