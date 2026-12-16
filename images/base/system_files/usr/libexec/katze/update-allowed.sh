#!/usr/bin/env bash
# Whether an image may be downloaded without asking. Exits 1 on battery or on a metered
# connection, and prints why, one sentence per line: update-check.sh then leaves the download
# to the user, and update-notify.sh adds those sentences to its notice.
# Each image costs hundreds of MB. NetworkManager's Metered property: 1 = yes, 3 = guessed
# yes. Without NetworkManager, or without systemd-ac-power, nothing is held against it.
set -euo pipefail

allowed=0

if command -v systemd-ac-power >/dev/null && ! systemd-ac-power; then
  echo "This computer is on battery."
  allowed=1
fi

state=$(busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager \
  org.freedesktop.NetworkManager Metered 2>/dev/null) || state=
case "$state" in
  "u 1" | "u 3")
    echo "This connection is metered."
    allowed=1
    ;;
esac

exit "$allowed"
