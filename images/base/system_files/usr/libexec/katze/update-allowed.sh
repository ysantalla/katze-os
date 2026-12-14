#!/usr/bin/env bash
# ExecCondition for katze-update.service: a non-zero exit skips the download.
# Each image costs hundreds of MB, so do not fetch it over a metered connection.
# NetworkManager's Metered property: 1 = yes, 3 = guessed yes. Without NetworkManager, allow it.
set -euo pipefail

state=$(busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager \
  org.freedesktop.NetworkManager Metered 2>/dev/null) || exit 0

case "$state" in
  "u 1" | "u 3")
    echo "Metered connection: skipping the image download"
    exit 1
    ;;
esac

# An image that showed no login screen on this machine (boot-check.sh) is not downloaded
# again: applied at the next start, it would be undone again. The next build is another digest.
BAD=/var/lib/katze/boot/bad
if [[ -s $BAD ]]; then
  ref=$(bootc status --format=json |
    jq -r '.status.booted.image.image | select(.transport == "registry") | .image // empty') || ref=
  # A lookup that fails must not stop updates: bootc will report the same problem itself
  if [[ -n $ref ]] && latest=$(skopeo inspect --no-tags --format '{{.Digest}}' "docker://$ref" 2>/dev/null) &&
    grep -qx "$latest" "$BAD"; then
    echo "$ref is still the image that did not start here: skipping the download"
    exit 1
  fi
fi
