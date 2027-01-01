# Bounded duplicate-start classification only. Never grants or removes a run
# lock, sends a signal, focuses another app, or decides that an editor is healthy.
# Same-owner admission marker is advisory, ignored when uncertain.
ad_run_recent_duplicate() {
    local launcher="$1" argc="$2" now="$3" born="$4" owner="$5" helper="$6" actual_birth="$7" saved_birth="$8" holders="$9"
    [ "$launcher" = 1 ] && [ "$argc" = 0 ] || return 1
    [[ "$now" =~ ^[0-9]{1,10}$ && "$born" =~ ^[0-9]{1,10}$ && "$owner" =~ ^[1-9][0-9]{0,8}$ && "$helper" =~ ^[1-9][0-9]{0,8}$ ]] || return 1
    [ "$owner" != "$helper" ] && [ -n "$actual_birth" ] && [ "$actual_birth" = "$saved_birth" ] || return 1
    [ "$((10#$now))" -ge "$((10#$born))" ] && [ "$((10#$now-10#$born))" -le 45 ] || return 1
    printf '%s\n' "$holders" | grep -Fxq "$helper"
}
ad_run_marker_regular() {
    local marker="$1" owner="$2"
    [ -f "$marker" ] && [ ! -L "$marker" ] &&
        [ "$(/usr/bin/stat -f '%u:%Lp:%l' "$marker" 2>/dev/null)" = "$owner:600:1" ] &&
        [ "$(/usr/bin/stat -f '%z' "$marker" 2>/dev/null)" -le 128 ] 2>/dev/null
}
ad_run_publish_admission() (
    local root="$1" owner="$2" helper="$3" marker tmp birth now
    marker="$root/.altium-run-admission"
    if [ -e "$marker" ] || [ -L "$marker" ]; then ad_run_marker_regular "$marker" "$UID" || exit 1; fi
    birth="$(/bin/ps -o lstart= -p "$owner" 2>/dev/null)" || exit 1
    [ -n "$birth" ] && [ "${#birth}" -le 48 ] || exit 1
    now="$(date +%s)" || exit 1
    umask 077
    tmp="$(mktemp "$root/.altium-run-admission.XXXXXXXX")" || exit 1
    trap 'rm -f "$tmp"' EXIT
    printf '%s\n%s\n%s\n%s\n' "$now" "$owner" "$helper" "$birth" > "$tmp" || exit 1
    if [ -e "$marker" ] || [ -L "$marker" ]; then ad_run_marker_regular "$marker" "$UID" || exit 1; fi
    mv -f "$tmp" "$marker"
)
ad_run_duplicate_start() {
    local root="$1" launcher="$2" argc="$3" marker="$1/.altium-run-admission" born owner helper saved_birth extra actual_birth now holders
    [ "$launcher" = 1 ] && [ "$argc" = 0 ] || return 1
    [ ! -e "$root/.altium-stopped" ] && [ ! -L "$root/.altium-stopped" ] || return 1
    ad_run_marker_regular "$marker" "$UID" || return 1
    {
        IFS= read -r born && IFS= read -r owner && IFS= read -r helper && IFS= read -r saved_birth &&
            ! IFS= read -r extra && [ -z "$extra" ]
    } < "$marker" || return 1
    [[ "$owner" =~ ^[1-9][0-9]{0,8}$ && "$helper" =~ ^[1-9][0-9]{0,8}$ ]] || return 1
    actual_birth="$(/bin/ps -o lstart= -p "$owner" 2>/dev/null)" || return 1
    now="$(date +%s)" || return 1
    holders="$(run_lock_holders)" || return 1
    ad_run_recent_duplicate "$launcher" "$argc" "$now" "$born" "$owner" "$helper" "$actual_birth" "$saved_birth" "$holders"
}
