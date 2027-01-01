#!/bin/bash
set -euo pipefail
H="$(cd "$(dirname "$0")/.." && pwd)"
. "$H/run-admission.sh"
ok=(1 0 1000 980 111 222 'birth A' 'birth A' $'222\n333')
ad_run_recent_duplicate "${ok[@]}"
for i in 0 1 2 3 4 5 6 7 8; do
    bad=("${ok[@]}"); bad[$i]=unknown
    if ad_run_recent_duplicate "${bad[@]}"; then echo "unexpected admission $i";exit 1; fi
done
for born in 954 1001 9999999999999 -1 09x; do
    bad=("${ok[@]}"); bad[3]="$born"
    if ad_run_recent_duplicate "${bad[@]}"; then exit 1; fi
done
bad=("${ok[@]}");bad[3]=955;ad_run_recent_duplicate "${bad[@]}"
bad=("${ok[@]}");bad[1]=1;! ad_run_recent_duplicate "${bad[@]}"
bad=("${ok[@]}");bad[0]=0;! ad_run_recent_duplicate "${bad[@]}"
bad=("${ok[@]}");bad[8]=1222;! ad_run_recent_duplicate "${bad[@]}"
bad=("${ok[@]}");bad[5]=111;! ad_run_recent_duplicate "${bad[@]}"
t="$(mktemp -d)";trap 'rm -rf "$t"' EXIT
m="$t/.altium-run-admission"
ad_run_publish_admission "$t" "$$" 222
ad_run_marker_regular "$m" "$UID"
run_lock_holders(){ printf '222\n'; }
ad_run_duplicate_start "$t" 1 0
touch "$t/.altium-stopped";! ad_run_duplicate_start "$t" 1 0;rm "$t/.altium-stopped"
! ad_run_duplicate_start "$t" 1 1
run_lock_holders(){ printf '333\n'; }
! ad_run_duplicate_start "$t" 1 0
chmod 644 "$m";! ad_run_marker_regular "$m" "$UID"
! ad_run_publish_admission "$t" "$$" 222
rm "$m"; printf 'untouched' > "$t/foreign"; ln -s "$t/foreign" "$m"
! ad_run_publish_admission "$t" "$$" 222
[ "$(cat "$t/foreign")" = untouched ]
echo 'PASS exact recent no-argument classification, stale/uncertain, birth, holder, marker, and symlink negatives'
