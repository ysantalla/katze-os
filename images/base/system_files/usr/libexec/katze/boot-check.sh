#!/usr/bin/env bash
# The first time an image starts: does the login screen come up? If it does not, go back to
# the image that ran before and restart, and remember this one so it is not downloaded again
# (update-allowed.sh). An image that has shown its login screen once is not checked again:
# what breaks it later is not in the image.
#
# Written after 2026-12-14, when an image with KDE half upgraded stopped at a black screen
# with a pointer: the login manager and KWin ran, and the greeter exited at start.
#
# It only sees a start that gets as far as graphical.target. To turn it off:
#   sudo systemctl mask katze-boot-check.service
set -euo pipefail

DIR=${KATZE_BOOT_DIR:-/var/lib/katze/boot}
# Seconds the login screen gets to appear, counted from this service's start
WAIT=${KATZE_BOOT_WAIT:-90}

mkdir -p "$DIR"
touch "$DIR/good" "$DIR/bad"

status=$(bootc status --format=json)
digest=$(jq -r '.status.booted.image.imageDigest // empty' <<<"$status")
version=$(jq -r '.status.booted.image.version // "unknown"' <<<"$status")
previous=$(jq -r '.status.rollback.image.imageDigest // empty' <<<"$status")

# A deployment that is not a container image has nothing to go back from
[[ -n $digest ]] || exit 0
grep -qx "$digest" "$DIR/good" && exit 0

login_screen_is_up() {
  # Someone at the screen has logged in: it was up. Not the first-run wizard, a system user
  loginctl list-sessions --json=short 2>/dev/null |
    jq -e 'any(.[]; .class == "user" and .seat != null and .uid >= 1000)' >/dev/null && return 0
  pgrep -u plasmalogin -f plasma-login-greeter >/dev/null
}

# Up three times in a row, five seconds apart, so that a greeter that starts and exits does not count
seen=0
for ((waited = 0; waited < WAIT; waited += 5)); do
  if login_screen_is_up; then seen=$((seen + 1)); else seen=0; fi
  ((seen >= 3)) && break
  sleep 5
done

if ((seen >= 3)); then
  echo "$digest" >>"$DIR/good"
  # Keep the last ten
  tail -n 10 "$DIR/good" >"$DIR/good.new" && mv "$DIR/good.new" "$DIR/good"
  # The notice about an undone update ends with the first other image that starts
  [[ -f $DIR/undone && $(sed -n 2p "$DIR/undone") != "$digest" ]] && rm -f "$DIR/undone"
  echo "Image $version shows its login screen"
  exit 0
fi

echo "Image $version did not show its login screen in $WAIT seconds" >&2
if [[ -z $previous || $previous == "$digest" ]]; then
  echo "There is no other image to go back to" >&2
  exit 1
fi
if grep -qx "$previous" "$DIR/bad"; then
  echo "The image before this one failed here too: staying on this one" >&2
  exit 1
fi

echo "$digest" >>"$DIR/bad"
tail -n 10 "$DIR/bad" >"$DIR/bad.new" && mv "$DIR/bad.new" "$DIR/bad"
# Read by boot-undone.sh at the next login: the version undone, and the image gone back to
printf '%s\n%s\n' "$version" "$previous" >"$DIR/undone"
chmod 0644 "$DIR/undone"

echo "Going back to the image before it and restarting" >&2
bootc rollback
systemctl reboot
