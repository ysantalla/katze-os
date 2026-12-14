#!/usr/bin/env bash
# Tells the logged-in user that boot-check.sh undid an update, at each login until an image
# other than the one it went back to starts.
set -euo pipefail

version=$(sed -n 1p /var/lib/katze/boot/undone)
notify-send --app-name="System update" --icon=dialog-warning \
  "An update was undone" \
  "Version $version did not reach the login screen, so the system went back to the one before. It will not be downloaded again; the next build will. Details: journalctl -b -1 -u katze-boot-check"
