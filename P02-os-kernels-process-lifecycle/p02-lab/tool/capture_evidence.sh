#!/bin/sh
# Reproducible "operator + observer" run on macOS/Linux.
#
# Does what you would do by hand with two terminals:
#   terminal 1: dart run bin/parent.dart --busy-seconds N
#   terminal 2: ps / lsof on the printed child PID, first while the child is
#               calculating (running), then while it waits for Enter (blocked)
#   terminal 1: press Enter
# Enter is delivered through a FIFO, so the child really blocks in read().
#
# Usage (from p02-lab/):  sh tool/capture_evidence.sh <label> [busy_seconds]
# Writes evidence/run-<label>.log and evidence/inspect-<label>.txt
set -eu
cd "$(dirname "$0")/.."
label=${1:-run}
busy=${2:-4}
log="evidence/run-$label.log"
out="evidence/inspect-$label.txt"
mkdir -p evidence
tmp=$(mktemp -d)
fifo="$tmp/stdin"
mkfifo "$fifo"

cols='pid,ppid,stat,time,%cpu,rss,vsz,comm'

{
  echo "# P02 inspection ($label) — observed on $(uname -sm), $(sw_vers -productVersion 2>/dev/null || uname -r)"
  echo "# started $(date '+%Y-%m-%dT%H:%M:%S%z'); command: dart run bin/parent.dart --busy-seconds $busy"
  echo "# ps columns: STAT R=running/runnable S=sleeping(<20s) +=foreground; TIME=CPU time; RSS,VSZ in KiB"
} > "$out"

# Keep the FIFO open for writing on fd 3 so the child's read() blocks
# instead of seeing end-of-file.
dart run bin/parent.dart --busy-seconds "$busy" < "$fifo" > "$log" 2>&1 &
runner=$!
exec 3> "$fifo"

# wait for the child to announce itself
i=0
until grep -q '\[child .*started' "$log" 2>/dev/null; do
  i=$((i+1)); [ $i -gt 200 ] && { echo "child did not start" >&2; exit 1; }
  sleep 0.1
done
child=$(sed -n 's/^\[child  \([0-9]*\) .*started:.*/\1/p' "$log" | head -1)
parent=$(sed -n 's/^\[parent \([0-9]*\) .*started:.*/\1/p' "$log" | head -1)
sleep 1

{
  echo
  echo "## Sample 1 at $(date '+%H:%M:%S') — child busy calculating (expected: running)"
  echo "\$ ps -o $cols -p $child,$parent"
  ps -o "$cols" -p "$child,$parent"
  echo
  echo "## Process tree (walk PPID upwards from the child)"
  p=$child
  while [ "$p" -gt 1 ]; do
    ps -o pid=,ppid=,comm= -p "$p" || break
    p=$(ps -o ppid= -p "$p" | tr -d ' ')
  done
  echo
  echo "## Full command lines"
  echo "\$ ps -o pid,args -p $parent,$child"
  ps -o pid,args -p "$parent,$child"
} >> "$out"

# wait until the child is at its prompt and the busy loop has finished
until grep -q 'waiting for Enter' "$log"; do sleep 0.1; done
sleep 2

{
  echo
  echo "## Sample 2 at $(date '+%H:%M:%S') — child at the Enter prompt (expected: blocked)"
  echo "\$ ps -o $cols -p $child,$parent"
  ps -o "$cols" -p "$child,$parent"
  echo
  echo "## Threads (Dart VM is multithreaded): ps -M -p <pid> | count"
  echo "child  $child threads: $(ps -M -p "$child" | tail -n +2 | wc -l | tr -d ' ')"
  echo "parent $parent threads: $(ps -M -p "$parent" | tail -n +2 | wc -l | tr -d ' ')"
  echo "\$ ps -M -p $child"
  ps -M -p "$child"
  echo
  echo "## Standard streams of the child (file descriptors 0,1,2)"
  echo "\$ lsof -a -p $child -d 0,1,2"
  lsof -a -p "$child" -d 0,1,2 2>&1 || echo "lsof unavailable"
} >> "$out"

# press Enter
echo >&3
exec 3>&-
wait "$runner" || true
sleep 0.2

{
  echo
  echo "## After Enter at $(date '+%H:%M:%S')"
  echo "\$ ps -o pid,stat -p $child   (child should be gone: terminated and reaped)"
  ps -o pid,stat -p "$child" || echo "(no such process — exited and reaped)"
  echo
  echo "## output/child-result.txt"
  cat output/child-result.txt
} >> "$out"
rm -rf "$tmp"
echo "wrote $log and $out"
