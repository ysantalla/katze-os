#!/usr/bin/env bash
# Tells the logged-in user what is known about a system update (update-state.sh), with one
# button for the next step:
#   available    Download    starts katze-update-download.service: nothing is fetched before
#   downloading  Cancel      stops it; what was fetched is kept
#   failed       Try again   starts it again
#   ready        Restart now through Plasma. It never restarts by itself.
# Runs as the user. polkit lets the user at the screen start and stop that one unit
# (50-katze-update.rules).
# The notice leaves the screen by itself and stays in Plasma's notification history, where
# its button still works, because this script keeps waiting for it. So it is also there for
# someone who has Do Not Disturb on, which hides the notice itself.
# katze-update-announce.service restarts this when the state changes, and
# katze-update-remind.service once a day while a downloaded update waits: stopping it closes
# the notice, and the new one replaces it.
set -euo pipefail

DIR=/run/katze
DOWNLOAD=katze-update-download.service
# How long Plasma keeps a notice that asks for something on screen, in milliseconds
ON_SCREEN=$((4 * 60 * 60 * 1000))

BUS=org.freedesktop.Notifications
OBJECT=/org/freedesktop/Notifications

# Plasma reads a notice's text as markup, and these come from the registry
plain() {
  local text=$1
  text=${text//&/&amp;}
  text=${text//</&lt;}
  printf '%s' "${text//>/&gt;}"
}

state=$(cat "$DIR/update-state")
version=$(plain "$(cat "$DIR/update-version" 2>/dev/null || true)")
# What it changes, when the build said so
changes=$(plain "$(cat "$DIR/update-changes" 2>/dev/null || true)")
on_screen=$ON_SCREEN

case "$state" in
  available)
    summary="Update available"
    key=download label="Download"
    body="Version $version"
    size=$(plain "$(cat "$DIR/update-size" 2>/dev/null || true)")
    [[ -n $size ]] && body+=", $size to download"
    body+=". Nothing is downloaded until you ask."
    # On battery, or on a connection that charges for data: say so, and leave it to the user
    caution=$(/usr/libexec/katze/update-allowed.sh) || body+=$'\n'"${caution//$'\n'/ }"
    [[ -n $changes ]] && body+=$'\n\n'"$changes"
    ;;
  downloading)
    summary="Downloading the update"
    key=cancel label="Cancel"
    body="Version $version. It goes on in the background, and another notice says when it is ready."
    on_screen=10000
    ;;
  failed)
    summary="The update was not downloaded"
    key=download label="Try again"
    body="Version $version. The connection may have dropped. What was downloaded is kept, so trying again goes on from there."
    ;;
  ready)
    summary="Update ready"
    key=reboot label="Restart now"
    body="Version $version will be applied on the next restart."
    [[ -n $changes ]] && body+=$'\n\n'"$changes"
    ;;
  *) exit 0 ;;
esac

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
    "System update" 0 system-software-update "$summary" "$body" \
    2 "$key" "$label" 0 "$on_screen") || return 0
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
    *".ActionInvoked (uint32 $id, '$key')") action=$key; break ;;
    # Reason 1, expired: Plasma says so after the notice leaves the screen, and keeps
    # it in the history. Leaving now would take it out of there (close_notice).
    *".NotificationClosed (uint32 $id, uint32 1)") ;;
    *".NotificationClosed (uint32 $id, "*) break ;;
  esac
done <&"${MONITOR[0]}"

case "$action" in
  # The state changes as the unit starts or stops, and the next notice replaces this one
  download) systemctl start --no-block "$DOWNLOAD" ;;
  cancel) systemctl stop --no-block "$DOWNLOAD" ;;
  # Ask Plasma, so apps with unsaved work can object. Plain reboot only without Plasma.
  reboot)
    busctl --user call org.kde.Shutdown /Shutdown org.kde.Shutdown logoutAndReboot ||
      systemctl reboot
    ;;
esac
