#!/bin/bash
# Sourced by altium-wine.sh. Keep compatible with macOS Bash 3.2.
#
# The host editor PID is held by launch_logged. The Windows process identity
# (PID + creation time) and prefix-local browser selection are still checked by
# altium-ui-ready.exe. Never use a global browser/loader kill.

# Bash's own job table prevents signaling a PID which is no longer our job.
# Avoid a job-spec or process-group signal: the editor can share a group.
webview2_watchdog_job_active() {
    local id="$1" owned
    owned="$(jobs -p)"
    case $'\n'"$owned"$'\n' in
        *$'\n'"$id"$'\n'*) kill -0 "$id" 2>/dev/null ;;
        *) return 1 ;;
    esac
}

webview2_watchdog_editor_alive() {
    [ "$watchdog_cancelled" = 0 ] &&
        kill -0 "$watchdog_editor_pid" 2>/dev/null
}

# Break long delays promptly on editor exit or a TERM from launch_logged.
webview2_watchdog_pause() {
    local ticks=$(($1 * 5))
    while [ "$ticks" -gt 0 ]; do
        webview2_watchdog_editor_alive || return 1
        sleep 0.2
        ticks=$((ticks - 1))
    done
    webview2_watchdog_editor_alive
}

# Run one readiness or cleanup command as a directly owned child. The shell
# execs Wine in-place (without a command-substitution shell or an output pipe).
# A hung wineserver can make this otherwise small Windows client wait forever.
# Return 124 on timeout, 125 on cancellation. Do not retry a timed-out probe:
# if the kernel is blocking a client in I/O, even SIGKILL can be deferred.
webview2_watchdog_probe() {
    local probe_pid ticks=0 status=0
    webview2_watchdog_editor_alive || return 125
    (
        # Check again immediately before creating a Wine client. The parent
        # also checks throughout the probe, and cancels this exact child.
        webview2_watchdog_editor_alive || exit 125
        export WINEDEBUG=-all
        exec "$WINE" "$readiness_helper" "$@"
    ) </dev/null > "$watchdog_capture" 2>/dev/null &
    probe_pid=$!

    # The parent may have received TERM between fork and saving $!. Its trap
    # only sets the cancellation flag, so we still own and can stop the child.
    while webview2_watchdog_job_active "$probe_pid"; do
        if ! webview2_watchdog_editor_alive; then status=125; break; fi
        if [ "$ticks" -ge 50 ]; then status=124; break; fi
        sleep 0.2
        ticks=$((ticks + 1))
    done

    if [ "$status" -ne 0 ]; then
        # Kill only the exact probe, never the editor/server/process group.
        if webview2_watchdog_job_active "$probe_pid"; then
            kill -KILL "$probe_pid" 2>/dev/null
        fi
        ticks=0
        while webview2_watchdog_job_active "$probe_pid" && [ "$ticks" -lt 5 ]; do
            sleep 0.2
            ticks=$((ticks + 1))
        done
        # Do not wait for a process stuck in uninterruptible kernel I/O.
        if ! webview2_watchdog_job_active "$probe_pid"; then
            wait "$probe_pid" 2>/dev/null || :
        fi
        return "$status"
    fi

    wait "$probe_pid" 2>/dev/null || status=$?
    webview2_watchdog_editor_alive || return 125
    return "$status"
}

# Called in launch_logged's parent; its TERM is handled by the watchdog rather
# than killing a shell which is waiting on a separate command substitution.
webview2_watchdog_stop() {
    local id="$1" ticks=0
    if webview2_watchdog_job_active "$id"; then
        kill -TERM "$id" 2>/dev/null
    fi
    while webview2_watchdog_job_active "$id" && [ "$ticks" -lt 25 ]; do
        sleep 0.2
        ticks=$((ticks + 1))
    done
    if webview2_watchdog_job_active "$id"; then
        # If the watchdog itself is stuck in a kernel call, don't force-kill
        # its shell before its cancellation handler can clean up the child.
        warn "WebView2 watchdog has not stopped; not waiting for a blocked process."
    else
        wait "$id" 2>/dev/null || :
    fi
}

# Some Altium WebView2 sessions have a thread that spins under Wine and floods
# wineserver, more than halving PCB frame rate. Wait for the editor to respond
# and be idle before cleanup; a fixed delay can interrupt a large board's
# startup and cause "Invalid window handle". KILL_WEBVIEW2=0 disables this.
# Must be called as a background function, so traps remain local to its shell.
webview2_watchdog() {
    local watchdog_editor_pid="$1" readiness_helper="$WINE_BIN_DIR/altium-ui-ready.exe"
    local ready_polls=0 started=$SECONDS status ui_pids ui_cpu identity editor_identity=""
    local watchdog_cancelled=0 watchdog_capture
    trap 'watchdog_cancelled=1' TERM INT HUP
    [ -x "$readiness_helper" ] || readiness_helper="$TOOLS_DIR/altium-ui-ready.exe"
    [ -x "$readiness_helper" ] || { warn "WebView2 cleanup needs the UI readiness helper; leaving the browser running."; return; }

    # mktemp creates a private file on the host, not in the Wine mapping
    # volume; a killed-but-kernel-blocked child cannot hold a pipe open.
    watchdog_capture="$(mktemp "${TMPDIR:-/tmp}/altium-webview2-watchdog.XXXXXXXX")" ||
        { warn "WebView2 cleanup cannot create its temporary output file."; return; }

    if webview2_watchdog_pause 20; then
        while webview2_watchdog_editor_alive; do
            status=0
            webview2_watchdog_probe || status=$?
            case "$status" in
                124) warn "WebView2 readiness probe timed out; leaving the browser running."; break ;;
                125) break ;;
            esac
            # A complete helper response is one identity line, possibly CRLF.
            identity="$(cat "$watchdog_capture")"
            identity="${identity%$'\r'}"
            if [ "$status" -eq 3 ]; then
                if [ -n "$editor_identity" ] || [ $((SECONDS - started)) -ge 180 ]; then break; fi
            elif [[ "$identity" =~ ^[0-9]+:[0-9a-fA-F]{16}$ ]]; then
                [ -n "$editor_identity" ] && [ "$identity" != "$editor_identity" ] && break
                editor_identity="$identity"
            else
                # A missing/malformed result must not count as a ready poll.
                status=1
            fi

            # Conservatively defer if any AD26 instance is busy. This is a
            # read-only host CPU check; the helper performs prefix-safe cleanup.
            ui_pids="$(pgrep -if '^C:.*[\\]X2[.]EXE([[:space:]]|$)' | paste -sd, -)"
            ui_cpu="$(ps -p "${ui_pids:-0}" -o %cpu= 2>/dev/null | awk 'BEGIN {m=-1} {if ($1>m)m=$1} END {if(m>=0)print int(m)}')"
            if [ "$status" -eq 0 ] && [ -n "$ui_cpu" ] && [ "$ui_cpu" -lt 20 ]; then
                ready_polls=$((ready_polls + 1))
            else
                ready_polls=0
            fi

            if [ "$ready_polls" -ge 2 ] && [ -n "$editor_identity" ] &&
                webview2_watchdog_editor_alive; then
                status=0
                webview2_watchdog_probe --cleanup "$editor_identity" || status=$?
                case "$status" in
                    124) warn "WebView2 cleanup probe timed out; no further cleanup attempted."; break ;;
                    125|3) break ;;
                    *) cat "$watchdog_capture" ;;
                esac
            fi
            webview2_watchdog_pause 10 || break
        done
    fi
    rm -f "$watchdog_capture"
}
