#!/usr/bin/env bash
# Tells the logged-in user that an update is ready. Runs as the user, never reboots by itself.
# The notice closes by itself after LIFETIME, and when this script is stopped, so it never
# holds katze-update-notify.service for days: katze-update-announce.service starts it again
# for a newer version, and once a day while the update waits.
set -euo pipefail

# notify-send stops waiting after --expire-time, in milliseconds
LIFETIME=$((4 * 60 * 60 * 1000))

version=$(cat /run/katze/update-pending)
# What it changes, when the build said so (update-state.sh)
changes=$(cat /run/katze/update-changes 2>/dev/null || true)
body="Version $version will be applied on the next restart."
[[ -n $changes ]] && body+=$'\n\n'"$changes"

# Plasma keeps a notice whose notify-send has gone, with a button that does nothing,
# so close it by its ID on the way out
id_file=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/katze-update-notice.XXXXXX")
close_notice() {
  local id
  id=$(cat "$id_file" 2>/dev/null || true)
  rm -f "$id_file"
  [[ $id =~ ^[0-9]+$ ]] || return 0
  busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
    org.freedesktop.Notifications CloseNotification u "$id" >/dev/null 2>&1 || true
}
trap close_notice EXIT
# Bash only runs the EXIT trap for a signal that has a trap of its own
trap 'exit 0' TERM INT

action=$(notify-send --app-name="System update" --icon=system-software-update \
  --expire-time="$LIFETIME" --id-fd=3 --action=reboot="Restart now" \
  "Update ready" "$body" 3>"$id_file")

# Ask Plasma, so apps with unsaved work can object. Plain reboot only without Plasma.
if [[ "$action" == reboot ]]; then
  busctl --user call org.kde.Shutdown /Shutdown org.kde.Shutdown logoutAndReboot \
    || systemctl reboot
fi
