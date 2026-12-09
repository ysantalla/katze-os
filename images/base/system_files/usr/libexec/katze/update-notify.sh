#!/usr/bin/env bash
# Tells the logged-in user that an update is ready. Runs as the user, never reboots by itself.
# The notice leaves the screen by itself after ON_SCREEN and stays in Plasma's notification
# history, where its button still works, because this script keeps waiting for it. So it is
# also there for someone who has Do Not Disturb on, which hides the notice itself.
# katze-update-announce.service restarts this for a newer version, and once a day while the
# update waits: stopping it closes the notice, and the new one replaces it.
set -euo pipefail

# How long Plasma keeps the notice on screen, in milliseconds
ON_SCREEN=$((4 * 60 * 60 * 1000))

BUS=org.freedesktop.Notifications
OBJECT=/org/freedesktop/Notifications

version=$(cat /run/katze/update-pending)
# What it changes, when the build said so (update-state.sh)
changes=$(cat /run/katze/update-changes 2>/dev/null || true)
body="Version $version will be applied on the next restart."
[[ -n $changes ]] && body+=$'\n\n'"$changes"

# Plasma keeps a notice whose sender has gone, with a button that does nothing,
# so close it by its ID on the way out
id=
close_notice() {
  [[ -n ${MONITOR_PID:-} ]] && kill "$MONITOR_PID" 2>/dev/null
  [[ $id =~ ^[0-9]+$ ]] || return 0
  busctl --user call "$BUS" "$OBJECT" "$BUS" CloseNotification u "$id" >/dev/null 2>&1 || true
}
trap close_notice EXIT
# Bash only runs the EXIT trap for a signal that has a trap of its own
trap 'exit 0' TERM INT

# Listen before the notice exists, so no answer is missed. notify-send is not used:
# it stops waiting when the notice leaves the screen.
coproc MONITOR { exec gdbus monitor --session --dest "$BUS" --object-path "$OBJECT"; }

# Notify(app name, replaces, icon, summary, body, actions, hints, timeout) returns "u <id>"
show_notice() {
  local reply
  reply=$(busctl --user call "$BUS" "$OBJECT" "$BUS" Notify 'susssasa{sv}i' \
    "System update" 0 system-software-update "Update ready" "$body" \
    2 reboot "Restart now" 0 "$ON_SCREEN") || return 0
  id=${reply#u }
}

# Wait for the button, or for the notice to be closed. The loop also ends when the
# monitor does.
action=
while IFS= read -r line; do
  case "$line" in
    # The monitor says who has the name when it starts, and again after Plasma's shell
    # restarts, which loses every notice and starts their IDs from 1: forget ours, so
    # another application's notice is never taken for it, and show it again.
    "The name $BUS does not have an owner") id= ;;
    "The name $BUS is owned by "*) id=; show_notice ;;
    *".ActionInvoked (uint32 $id, 'reboot')") action=reboot; break ;;
    # Reason 1, expired: Plasma says so after the notice leaves the screen, and keeps
    # it in the history. Leaving now would take it out of there (close_notice).
    *".NotificationClosed (uint32 $id, uint32 1)") ;;
    *".NotificationClosed (uint32 $id, "*) break ;;
  esac
done <&"${MONITOR[0]}"

# Ask Plasma, so apps with unsaved work can object. Plain reboot only without Plasma.
if [[ "$action" == reboot ]]; then
  busctl --user call org.kde.Shutdown /Shutdown org.kde.Shutdown logoutAndReboot \
    || systemctl reboot
fi
