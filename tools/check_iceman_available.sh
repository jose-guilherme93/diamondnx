#!/usr/bin/env bash
# Probe opencode-go/iceman-contributor-free until it responds again.
# Usage: check_iceman_available.sh [interval_seconds]
set -u
INTERVAL="${1:-60}"
LOG="/tmp/opencode/iceman_probe.log"
FLAG="/tmp/opencode/iceman_available.flag"
mkdir -p /tmp/opencode
rm -f "$FLAG"
echo "$(date -Is) iceman probe started (interval=${INTERVAL}s)" >> "$LOG"
while true; do
  out="$(timeout 60 opencode run --archived --format json --model opencode-go/iceman-contributor-free 'Respond with exactly: OK' 2>&1)"
  rc=$?
  ts="$(date -Is)"
  if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'OK'; then
    echo "$ts AVAILABLE rc=0" >> "$LOG"
    printf '%s\n' "$(date -Is) iceman available" > "$FLAG"
    exit 0
  fi
  echo "$ts unavailable rc=$rc $(printf '%s' "$out" | tr '\n' ' ' | cut -c1-220)" >> "$LOG"
  sleep "$INTERVAL"
done
