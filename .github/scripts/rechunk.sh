#!/usr/bin/env bash
# Splits a built image into one layer per group of packages, so an update only downloads what changed.
# Usage: rechunk.sh <image in podman's storage> <published image, for its layout> <new OCI directory>
#
# It uses the rpm-ostree inside the image, so no other tool has to be pulled and verified. File times
# are zero in the result, so the same content gives the same layers.
#
# The result is a directory, to be pushed with skopeo and not with `podman push`: rpm-ostree writes
# the packages of each layer as an annotation in the manifest, and --previous-build needs them to
# keep the layout. Podman's storage drops them. Until 2026-12-24 every build therefore said "Found
# existing image at target but it's not chunked", and packages moved between layers every day.
set -euo pipefail

image=${1:?image}
previous=${2:?published image}
out=${3:?OCI directory}

mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# rpm-ostree runs from the new image, whose policy requires our signature with the key that image
# ships. After a key rotation the published image still carries the old key's signature and would be
# refused. It is only used here to keep the layer layout, so this one container reads it without
# checking signatures.
echo '{"default":[{"type":"insecureAcceptAnything"}]}' > "$work/policy.json"
chmod 0755 "$work"
chmod 0644 "$work/policy.json"

# --rootfs drops the image config, so the labels are passed again
mapfile -t labels < <(podman inspect "$image" --format '{{json .Labels}}' | jq -r '
  del(."ostree.commit", ."ostree.final-diffid", ."rpmostree.inputhash", ."quay.expires-after")
  | to_entries[] | "--label=\(.key)=\(.value)"')

podman run --rm --pull=never --privileged \
  --mount=type=image,src="$image",target=/rootfs \
  --mount=type=bind,src="$out",target=/out,rw \
  --mount=type=bind,src="$work/policy.json",target=/etc/containers/policy.json,ro \
  --entrypoint /usr/bin/rpm-ostree "$image" \
  compose build-chunked-oci --bootc --format-version=2 --max-layers 200 \
    --rootfs /rootfs --previous-build "$previous" "${labels[@]}" --output oci:/out

# The initramfs, 250 MB, shares a layer with every file that no package owns. Whether it is worth
# keeping apart depends on it being the same from one build to the next, which this shows
podman run --rm --network=none --entrypoint sh "$image" -c 'sha256sum /usr/lib/modules/*/initramfs.img'

# Without these annotations the next build could not keep this layout
manifest=$(skopeo inspect --raw "oci:$out")
jq -e '.layers[1:] | all(.annotations["ostree.components"] != null)' <<<"$manifest" > /dev/null ||
  { echo "The layers have lost their list of packages" >&2; exit 1; }

echo "$(jq '.layers | length' <<<"$manifest") layers. The largest:"
jq -r '.layers | sort_by(-.size)[:12][] | "\(.size / 1e6 | floor) MB  \(.annotations["ostree.components"] // "" | gsub(","; " ") | .[:90])"' <<<"$manifest"
# What a machine on the published image downloads. Not worth failing a build for.
if published=$(skopeo inspect --raw "$previous" 2>/dev/null); then
  jq -rn --argjson new "$manifest" --argjson old "$published" '
    ($old.layers | map(.digest)) as $have | [$new.layers[] | select(.digest as $d | $have | index($d) | not)]
    | "New since the published image: \(length) layers, \(map(.size) | add // 0 | . / 1e6 | floor) MB"'
fi
