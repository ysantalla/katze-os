#!/usr/bin/env bash
# Gives the user a config.toml of their own for voice dictation, a copy of the image's. Without one,
# "Enable History" in Voxtype's menu fails, since it writes to /etc, and its settings write a file
# with only what was changed, which replaces the image's and leaves dictation without its engine.
# A copy that nobody changed follows the image's; one that was changed is never touched.
set -euo pipefail

system=${KATZE_VOXTYPE_CONFIG:-/etc/voxtype/config.toml}
config=${XDG_CONFIG_HOME:-$HOME/.config}/voxtype/config.toml
seed=${XDG_DATA_HOME:-$HOME/.local/share}/katze/dictation-config.toml # the copy as it was made

if [[ -e $config || -L $config ]]; then
  cmp -s "$config" "$seed" || exit 0
  ! cmp -s "$config" "$system" || exit 0
fi
mkdir -p "${config%/*}" "${seed%/*}"
# The seed goes last: if this stops halfway, the user's file counts as changed and stays
cp --no-preserve=mode "$system" "$config"
cp --no-preserve=mode "$system" "$seed"
