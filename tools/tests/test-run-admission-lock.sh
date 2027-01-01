#!/bin/bash
# Real native lock contention, synthetic empty directory, no Wine or GUI.
set -euo pipefail
H="$(cd "$(dirname "$0")/.." && pwd)"
. "$H/run-admission.sh"
t="$(mktemp -d)";owner=""
cleanup(){ touch "$t/exit" 2>/dev/null || true;[ -z "$owner" ] || wait "$owner" || true;rm -rf "$t"; }
trap cleanup EXIT
# Exercise original lockf/FD9/background helper lifecycle in independent shell.
bash -c '
 set -e; root=$1; . "$2/run-admission.sh"
 exec 9>>"$root/.altium-run.lock"
 /usr/bin/lockf -s -t 4 9
 owner=$$
 (exec </dev/null >/dev/null 2>&1;while kill -0 "$owner" 2>/dev/null; do sleep 1; done) &
 helper=$!
 ad_run_publish_admission "$root" "$owner" "$helper"
 exec 9>&-
 touch "$root/ready"
 for i in $(seq 1 20); do [ ! -e "$root/exit" ] || exit 0;sleep 1;done
 exit 1
' owner "$t" "$H" &
owner=$!
for i in $(seq 1 20); do [ ! -e "$t/ready" ] || break;sleep 0.2;done
[ -e "$t/ready" ]
run_lock_holders(){ /usr/sbin/lsof -t "$t/.altium-run.lock" 2>/dev/null | grep -vx "$$"; }
exec 9>>"$t/.altium-run.lock"
status=0;/usr/bin/lockf -s -t 1 9 || status=$?
[ "$status" = 75 ]
ad_run_duplicate_start "$t" 1 0
! ad_run_duplicate_start "$t" 1 1
touch "$t/.altium-stopped";! ad_run_duplicate_start "$t" 1 0;rm "$t/.altium-stopped"
touch "$t/exit";wait "$owner";owner=""
! ad_run_duplicate_start "$t" 1 0
/usr/bin/lockf -s -t 5 9
exec 9>&-
echo 'PASS actual bounded native lock contention, exact holder, duplicate no-argument, file/stop negatives, owner exit and normal reacquire'
