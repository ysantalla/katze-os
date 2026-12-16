#!/usr/bin/env bash
# Writes what the desktop says about updates (update-notify.sh) to /run/katze, which a
# restart clears:
#   update-state    available   the registry has a newer image, and nothing was downloaded
#                   downloading katze-update-download.service is fetching it
#                   failed      that download gave up
#                   ready       an image is downloaded and will be applied on the next restart
#                   none        nothing to say
#   update-version  the new image's version
#   update-size     what the download adds, as bootc says it (update-check.sh writes it)
#   update-changes  what the new image changes (update-changes.sh)
# Usage: update-state.sh [downloading|failed]
# Without an argument the state is what bootc reports. A downloaded image is "ready" whatever
# the argument, and stays so when the registry moves on: one download per restart.
set -euo pipefail

DIR=${KATZE_RUN_DIR:-/run/katze}
BAD=${KATZE_BOOT_DIR:-/var/lib/katze/boot}/bad
LABEL=io.github.ysantalla.katze.changelog
event=${1:-}

status=$(bootc status --format=json)
field() { jq -r "$1 // empty" <<<"$status"; }
booted=$(field .status.booted.image.imageDigest)
staged=$(field .status.staged.image.version)
# What the last `bootc upgrade --check` saw in the registry
new=$(field .status.booted.cachedUpdate.imageDigest)

if [[ -n $staged ]]; then
  state=ready version=$staged
elif [[ $event == downloading || $event == failed ]]; then
  state=$event version=$(cat "$DIR/update-version" 2>/dev/null || true)
# An image that showed no login screen on this machine (boot-check.sh) is not offered again:
# applied at the next start, it would be undone again. The next build is another digest.
elif [[ -n $new && $new != "$booted" ]] && ! grep -qxs "$new" "$BAD"; then
  state=available version=$(field .status.booted.cachedUpdate.version)
  [[ -n $version ]] || version=${new:7:12}
else
  state=none version=
fi

mkdir -p "$DIR"
old="$(cat "$DIR/update-state" 2>/dev/null || echo none) $(cat "$DIR/update-version" 2>/dev/null || true)"
# Write only when something changes: every write shows a notification
[[ "$state $version" != "$old" ]] || exit 0

# What the new image changes, from the change list each build carries. Never worth failing
# an update for.
case "$state" in
  ready)
    # The list inside the downloaded image
    deployment=$(rpm-ostree status --json | jq -r '.deployments[] | select(.staged == true)
      | "/ostree/deploy/\(.osname)/deploy/\(.checksum).\(.serial)"' | head -1) || deployment=
    /usr/libexec/katze/update-changes.sh /usr/share/katze/changelog \
      "$deployment/usr/share/katze/changelog" > "$DIR/update-changes" 2>/dev/null || : > "$DIR/update-changes"
    ;;
  available)
    # Nothing is downloaded yet, so the same list comes from a label of the image
    list=$(mktemp)
    ref=$(field .status.booted.cachedUpdate.image.image)
    name=${ref##*/}
    [[ $name == *:* ]] && ref=${ref%:*}
    timeout 60 skopeo inspect --no-tags "docker://$ref@$new" 2>/dev/null |
      jq -r --arg label "$LABEL" '.Labels[$label] // "[]" | fromjson[]' > "$list" 2>/dev/null || : > "$list"
    /usr/libexec/katze/update-changes.sh /usr/share/katze/changelog "$list" \
      > "$DIR/update-changes" 2>/dev/null || : > "$DIR/update-changes"
    rm -f "$list"
    ;;
  none) rm -f "$DIR/update-changes" "$DIR/update-size" ;;
esac

echo "$version" > "$DIR/update-version"
# Last: the desktop reads the other files when this one changes
echo "$state" > "$DIR/update-state"
