#!/usr/bin/env bash
# What katze-update.timer runs: asks the registry for a newer image without downloading it.
# `bootc upgrade --check` only fetches the image's manifest, a few kB, so this also runs on
# battery and on a metered connection. The desktop then offers the download
# (update-state.sh, update-notify.sh), and nothing is fetched until the user asks.
#
# /etc/katze/update.conf can say `mode=auto`: the download then starts by itself on AC power
# and a connection that is not metered, as it did before 2026-12-16. The default is `mode=ask`.
set -euo pipefail

DIR=${KATZE_RUN_DIR:-/run/katze}
CONF=${KATZE_UPDATE_CONF:-/etc/katze/update.conf}
DOWNLOAD=katze-update-download.service

# A download in progress holds bootc's lock, and its state is not this script's to replace
if [[ "$(systemctl show -P ActiveState "$DOWNLOAD")" == activating ]]; then
  echo "A download is running: not checking"
  exit 0
fi

out=$(bootc upgrade --check 2>&1) || { echo "$out"; exit 1; }
echo "$out"

mkdir -p "$DIR"
# "Added layers:     12    Size: 345.6 MB": the layers the new image has and the running one lacks
size=$(sed -n 's/^Added layers:.*Size: *//p' <<<"$out" | head -1)
if [[ -n $size ]]; then
  echo "$size" > "$DIR/update-size"
else
  rm -f "$DIR/update-size"
fi

/usr/libexec/katze/update-state.sh

# The file is optional, and without it sed's error would end this script (pipefail)
mode=
[[ ! -r $CONF ]] || mode=$(sed -n 's/^mode=//p' "$CONF" | tail -1)
if [[ $mode == auto && "$(cat "$DIR/update-state" 2>/dev/null)" == available ]] &&
  /usr/libexec/katze/update-allowed.sh; then
  systemctl start --no-block "$DOWNLOAD"
fi
