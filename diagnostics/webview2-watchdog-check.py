#!/usr/bin/env python3
"""Mock-only tests of the launcher's directly owned WebView2 watchdog jobs.

No Wine installation, GUI, prefix, real process, or RAM disk is used.
Every child is in a fresh process session and is individually cleaned up.
"""
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "tools/ad26-webview2-watchdog.sh"
SHELL = "/bin/bash"
IDENTITY = "123:0011223344556677"
HARNESS = r'''
set -u
. "$WATCHDOG_SOURCE"
warn() { printf 'warning: %s\n' "$*"; }
# Keep production's polling topology, but shorten sleeps for synthetic tests.
sleep() { /bin/sleep 0.005; }
pgrep() { printf '99\n'; }
ps() { printf '%s\n' "$MOCK_CPU"; }
kill() {
    # Simulate a kernel-stuck child whose exact SIGKILL is accepted but whose
    # exit never happens. The test runner kills this mock PID after asserting
    # that the actual watchdog did not wait for it.
    if [ "$1" = -KILL ] && [ "$MOCK_STUBBORN" = 1 ] &&
        [ -s "$MOCK_PROBE_PID" ]; then
        local expected
        IFS= read -r expected < "$MOCK_PROBE_PID"
        if [ "$2" = "$expected" ]; then
            printf '%s\n' "$2" > "$MOCK_DEFERRED"
            return 0
        fi
    fi
    builtin kill "$@"
}
WINE="$MOCK_WINE"
WINE_BIN_DIR="$MOCK_ROOT"
TOOLS_DIR="$MOCK_ROOT"
# These are the only synthetic host processes targeted by this harness.
/bin/sleep 60 </dev/null >/dev/null 2>&1 &
editor=$!
printf '%s\n' "$editor" > "$MOCK_EDITOR_PID"
webview2_watchdog "$editor" > "$MOCK_LOG" 2>&1 &
watchdog=$!
printf '%s\n' "$watchdog" > "$MOCK_WATCHDOG_PID"
stop_editor() {
    builtin kill -KILL "$editor" 2>/dev/null || :
    wait "$editor" 2>/dev/null || :
}
trap stop_editor EXIT
wait_event() {
    local i=0 count file="$MOCK_EVENTS"
    [ "$1" != "mock browser cleanup" ] || file="$MOCK_LOG"
    while :; do
        count="$(grep -c "$1" "$file" 2>/dev/null || :)"
        [ "${count:-0}" -lt "$MOCK_EVENT_COUNT" ] || return 0
        if ! builtin kill -0 "$watchdog" 2>/dev/null; then
            printf 'watchdog exited before %s\n' "$1" >&2
            return 1
        fi
        [ "$i" -lt 1200 ] || return 1
        /bin/sleep 0.005
        i=$((i + 1))
    done
}
case "$MOCK_ACTION" in
    natural) wait "$watchdog" ;;
    stop)
        wait_event "$MOCK_EVENT" || exit 4
        webview2_watchdog_stop "$watchdog"
        ;;
    editor-during)
        wait_event "$MOCK_EVENT" || exit 4
        stop_editor
        wait "$watchdog"
        ;;
    editor-before)
        stop_editor
        wait "$watchdog"
        ;;
esac
if [ "$MOCK_ACTION" != editor-during ] && [ "$MOCK_ACTION" != editor-before ]; then
    builtin kill -0 "$editor" 2>/dev/null || exit 5
fi
if builtin kill -0 "$watchdog" 2>/dev/null; then
    printf 'watchdog still running\n' >&2
    exit 6
fi
printf 'watchdog finished\n'
'''

MOCK = r'''
import os, sys, time
assert os.environ["WINEDEBUG"] == "-all"
assert os.path.basename(sys.argv[1]) == "altium-ui-ready.exe"
args = sys.argv[2:]
action = "cleanup" if args else "readiness"
if args:
    assert args[0] == "--cleanup" and args[1] == "123:0011223344556677"
events = os.environ["MOCK_EVENTS"]
with open(events, "r") as f:
    prior = f.read()
with open(os.environ["MOCK_PROBE_PID"], "w") as f:
    f.write(str(os.getpid()) + "\n")
with open(events, "a") as f:
    f.write(f"{action} {os.getpid()} {os.getppid()}\n")
mode = os.environ["MOCK_MODE"]
if mode == "hang-ready" or (mode == "hang-cleanup" and args):
    while True:
        time.sleep(1)
if mode == "change" and "readiness" in prior:
    print("124:0011223344556677")
elif mode == "malformed":
    print("not a Windows identity")
elif mode == "no-window-second" and "readiness" in prior:
    sys.exit(3)
elif args:
    print("mock browser cleanup")
else:
    sys.stdout.write("123:0011223344556677\r\n")
sys.exit(0)
'''


class Watchdog(unittest.TestCase):
    def run_case(self, mode, action="natural", event="readiness",
                 stubborn=False, cpu="0", expected=None, event_count=1):
        with tempfile.TemporaryDirectory(prefix="ad-watchdog-mock-") as name:
            work = Path(name)
            helper = work / "altium-ui-ready.exe"
            helper.touch(mode=0o700)
            mock = work / "mock-wine"
            mock.write_text(f"#!{sys.executable}\n" + MOCK)
            mock.chmod(0o700)
            events = work / "events"
            events.touch()
            env = dict(os.environ, WATCHDOG_SOURCE=str(SOURCE), TMPDIR=name,
                       MOCK_ROOT=name, MOCK_MODE=mode, MOCK_ACTION=action,
                       MOCK_EVENT=event, MOCK_EVENT_COUNT=str(event_count), MOCK_CPU=cpu,
                       MOCK_STUBBORN="1" if stubborn else "0",
                       MOCK_WINE=str(mock), MOCK_EVENTS=str(events),
                       MOCK_LOG=str(work / "watchdog.log"),
                       MOCK_PROBE_PID=str(work / "probe.pid"),
                       MOCK_DEFERRED=str(work / "deferred"),
                       MOCK_EDITOR_PID=str(work / "editor.pid"),
                       MOCK_WATCHDOG_PID=str(work / "watchdog.pid"))
            start = time.monotonic()
            proc = subprocess.Popen([SHELL, "-c", HARNESS],
                                    env=env, stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, text=True,
                                    start_new_session=True)
            try:
                out, err = proc.communicate(timeout=15)
                self.assertEqual(proc.returncode, 0, (out, err))
                self.assertIn("watchdog finished", out)
                self.assertLess(time.monotonic() - start, 15)
                log = (work / "watchdog.log").read_text()
                self.assertNotIn("not waiting for a blocked process", log)
                calls = [line.split() for line in events.read_text().splitlines()]
                if expected is not None:
                    self.assertEqual([x[0] for x in calls], expected, log)
                watchdog_pid = int((work / "watchdog.pid").read_text())
                # The actual executable is the watchdog's direct child:
                # no intervening Wine command-substitution shell exists.
                self.assertTrue(all(int(x[2]) == watchdog_pid for x in calls),
                                calls)
                self.assertFalse(list(work.glob("altium-webview2-watchdog.*")))
                if stubborn:
                    deferred = int((work / "deferred").read_text())
                    self.assertEqual(deferred, int(calls[-1][1]))
                    os.kill(deferred, 0)  # still alive: did not wait/retry
                else:
                    for call in calls:
                        with self.assertRaises(ProcessLookupError, msg=str(call)):
                            os.kill(int(call[1]), 0)
                return log, [x[0] for x in calls]
            finally:
                # Clean only mock PIDs this private, freshly-created session
                # actually started (including the deliberately stuck mock).
                candidates = [proc.pid]
                for field in ("editor.pid", "watchdog.pid", "probe.pid"):
                    p = work / field
                    if p.exists() and p.read_text().strip().isdigit():
                        candidates.append(int(p.read_text()))
                for line in events.read_text().splitlines():
                    candidates.append(int(line.split()[1]))
                for pid in set(candidates):
                    try:
                        if os.getpgid(pid) == proc.pid:
                            os.kill(pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                proc.wait(timeout=3)

    def test_normal_readiness_and_cleanup(self):
        log, calls = self.run_case("normal", "stop", "mock browser cleanup")
        self.assertEqual(calls[:3], ["readiness", "readiness", "cleanup"])
        self.assertIn("mock browser cleanup", log)

    def test_hung_readiness_ends_watchdog(self):
        log, _ = self.run_case("hang-ready", expected=["readiness"])
        self.assertIn("readiness probe timed out", log)

    def test_term_during_hung_readiness(self):
        log, _ = self.run_case("hang-ready", "stop", expected=["readiness"])
        self.assertNotIn("timed out", log)

    def test_editor_exit_cancels_hung_readiness(self):
        self.run_case("hang-ready", "editor-during", expected=["readiness"])

    def test_editor_exit_during_initial_delay_does_not_start_probe(self):
        self.run_case("normal", "editor-before", expected=[])

    def test_hung_cleanup_ends_watchdog(self):
        log, _ = self.run_case("hang-cleanup",
                               expected=["readiness", "readiness", "cleanup"])
        self.assertIn("cleanup probe timed out", log)

    def test_changed_editor_identity_does_not_cleanup(self):
        self.run_case("change", expected=["readiness", "readiness"])

    def test_window_disappeared_does_not_cleanup(self):
        self.run_case("no-window-second", expected=["readiness", "readiness"])

    def test_busy_editor_does_not_cleanup(self):
        _, calls = self.run_case("normal", "stop", "readiness", cpu="80",
                                 event_count=3)
        self.assertGreaterEqual(len(calls), 3)
        self.assertNotIn("cleanup", calls)

    def test_malformed_identity_does_not_cleanup(self):
        _, calls = self.run_case("malformed", "stop", "readiness", event_count=3)
        self.assertGreaterEqual(len(calls), 3)
        self.assertNotIn("cleanup", calls)

    def test_sigkill_deferred_never_waits_and_never_retries(self):
        log, _ = self.run_case("hang-ready", stubborn=True,
                               expected=["readiness"])
        self.assertIn("readiness probe timed out", log)

    def test_sigkill_deferred_after_parent_term_never_waits(self):
        self.run_case("hang-ready", "stop", stubborn=True,
                      expected=["readiness"])


    def test_parent_stop_is_bounded_if_watchdog_itself_does_not_exit(self):
        script = r'''
set -u
. "$1"
warn() { printf '%s\n' "$*"; }
sleep() { /bin/sleep 0.005; }
( trap '' TERM; exec /bin/sleep 5 ) </dev/null >/dev/null 2>&1 &
pid=$!
trap 'builtin kill -KILL "$pid" 2>/dev/null || :; wait "$pid" 2>/dev/null || :' EXIT
/bin/sleep 0.03
webview2_watchdog_stop "$pid"
builtin kill -0 "$pid" 2>/dev/null
'''
        proc = subprocess.run([SHELL, "-c", script, "mock", str(SOURCE)],
                              capture_output=True, text=True, timeout=3,
                              start_new_session=True)
        self.assertEqual(proc.returncode, 0, (proc.stdout, proc.stderr))
        self.assertIn("not waiting for a blocked process", proc.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
