#!/usr/bin/env bash
# Runs inside the VM that tests/boot-test.sh starts, as a unit made from a credential.
# Answers on the serial port, which the host reads, and turns the VM off.
set -uo pipefail

say() { echo "KATZE-BOOT-TEST: $*" >/dev/ttyS0; }

# The greeter up four times in a row, five seconds apart, within three minutes
seen=0
for _ in $(seq 36); do
  if pgrep -u plasmalogin -f plasma-login-greeter >/dev/null; then seen=$((seen + 1)); else seen=0; fi
  ((seen >= 4)) && break
  sleep 5
done

failed=$(systemctl list-units --failed --no-legend --plain 'katze-*' | awk '{print $1}' | tr '\n' ' ')

if ((seen >= 4)) && [[ -z $failed ]]; then
  say "PASS the login screen is up, $(awk '{print int($1)}' /proc/uptime) s after the kernel started"
else
  ((seen >= 4)) || say "no login screen"
  [[ -z $failed ]] || say "failed units: $failed"
  {
    journalctl -b --no-pager -o cat -p warning -n 80
    journalctl -b --no-pager -o cat _UID="$(id -u plasmalogin)" -n 40
  } 2>&1 | sed 's/^/KATZE-BOOT-TEST: | /' >/dev/ttyS0
  say FAIL
fi
systemctl poweroff
