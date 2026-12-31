#!/bin/bash
# Translate ordinary local paths without starting Wine when the exact Z: drive
# is mapped to the host root. Other paths retain the bounded normal Wine lookup.
# Bash 3.2 compatible. Set DOCUMENT_ARGV_RESULT in the calling shell.
document_argv_direct_z() {
    local path="$1" component upper rest
    [ "${path#/}" != "$path" ] && [ -e "$path" ] || return 1
    [ -L "$PREFIX/dosdevices/z:" ] && [ "$(readlink "$PREFIX/dosdevices/z:")" = / ] || return 1
    # Conservative Win32 filename safety. Do not silently normalize a POSIX
    # symlink/.. sequence, invalid Win32 character or reserved device name.
    rest="${path#/}"
    while [ -n "$rest" ]; do
        component="${rest%%/*}"
        case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
        case "$component" in ''|.|..|*' '|*.) return 1 ;; esac
        case "$component" in *[\\:\<\>\"\|\?\*]*|*[[:cntrl:]]*) return 1 ;; esac
        upper="$(printf '%s' "${component%%.*}" | LC_ALL=C tr '[:lower:]' '[:upper:]')"
        case "$upper" in CON|PRN|AUX|NUL|'CONIN$'|'CONOUT$'|COM[1-9]|LPT[1-9]|COM[¹²³]|LPT[¹²³]) return 1 ;; esac
    done
    DOCUMENT_ARGV_RESULT="Z:${path//\//\\}"
}

document_argv_stopped() { [ -e "$WORK_ROOT/.altium-stopped" ]; }

# Use a private file, not command-substitution output pipes that a kernel-
# blocked child can retain forever. Only signal the exact directly owned job.
document_argv_wine_lookup() {
    local path="$1" capture pid ticks=0 status=0 output
    capture="$(mktemp "${TMPDIR:-/tmp}/altium-document-path.XXXXXXXX")" || return 1
    if document_argv_stopped; then rm -f "$capture"; return 125; fi
    (
        document_argv_stopped && exit 125
        export WINEDEBUG=-all
        exec "$WINE" winepath -w "$path"
    ) </dev/null >"$capture" 2>/dev/null &
    pid=$!
    while webview2_watchdog_job_active "$pid"; do
        if document_argv_stopped; then status=125; break; fi
        if [ "$ticks" -ge 100 ]; then status=124; break; fi
        sleep 0.2; ticks=$((ticks + 1))
    done
    if [ "$status" -ne 0 ]; then
        webview2_watchdog_job_active "$pid" && kill -KILL "$pid" 2>/dev/null
        ticks=0
        while webview2_watchdog_job_active "$pid" && [ "$ticks" -lt 5 ]; do sleep 0.2; ticks=$((ticks + 1)); done
        webview2_watchdog_job_active "$pid" || wait "$pid" 2>/dev/null || :
        rm -f "$capture"
        return "$status"
    fi
    wait "$pid" 2>/dev/null || status=$?
    if document_argv_stopped; then rm -f "$capture"; return 125; fi
    if [ "$status" != 0 ]; then rm -f "$capture"; return "$status"; fi
    # A completed conversion must return a single absolute Windows path.
    # Bound output size before reading the private regular file.
    [ "$(wc -c < "$capture")" -le 32768 ] && [ "$(wc -l < "$capture")" -le 1 ] || { rm -f "$capture"; return 1; }
    output="$(cat "$capture")"; rm -f "$capture"
    output="${output%$'\r'}"
    case "$output" in *$'\n'*|*[[:cntrl:]]*) return 1 ;; esac
    case "$output" in [a-zA-Z]:\\*|\\\\?*\\?*) DOCUMENT_ARGV_RESULT="$output" ;; *) return 1 ;; esac
}

document_argv_translate() {
    local arg="$1"
    DOCUMENT_ARGV_RESULT="$arg"
    document_argv_stopped && return 125
    # Preserve Windows drive/UNC paths, options and non-existing arguments.
    case "$arg" in [a-zA-Z]:*|\\\\*|-*) return 0 ;; esac
    [ -e "$arg" ] || return 0
    document_argv_direct_z "$arg" && return 0
    document_argv_wine_lookup "$arg"
}
