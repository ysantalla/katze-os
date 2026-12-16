#!/usr/bin/env bash
# What katze-update-download.service runs, when the user asks for it in the update notice
# (or update-check.sh, with mode=auto): downloads the new image, which the next restart
# applies. Nothing here restarts the machine.
# A connection that drops is tried again: bootc keeps the layers it has finished, so each
# attempt goes on from there (from bootc's design, not measured here).
set -euo pipefail

ATTEMPTS=${KATZE_UPDATE_ATTEMPTS:-5}
# Seconds between two attempts
PAUSE=${KATZE_UPDATE_PAUSE:-60}
STATE=/usr/libexec/katze/update-state.sh

# `systemctl stop`, which the notice's Cancel button runs, and the unit's time limit. Bash
# runs this once bootc has ended. The update is on offer again, and the layers stay.
trap '"$STATE" || true; exit 0' TERM

"$STATE" downloading
for ((attempt = 1; attempt <= ATTEMPTS; attempt++)); do
  if bootc upgrade; then
    "$STATE"
    exit 0
  fi
  echo "Attempt $attempt of $ATTEMPTS failed"
  if ((attempt < ATTEMPTS)); then
    sleep "$PAUSE"
  fi
done

"$STATE" failed
exit 1
