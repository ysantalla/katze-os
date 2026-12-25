#!/usr/bin/env bash
# What Meta+H and the Copilot key run: starts or stops dictating, or says why it cannot.
set -euo pipefail

if systemctl --user --quiet is-active katze-dictation.service; then
  exec /usr/bin/voxtype record toggle
fi

if [[ $(systemctl --user is-active katze-dictation-model.service) == activating ]]; then
  title="Voice dictation is not ready yet"
  text="The speech model is still being compiled. A notice says when it is done."
else
  title="Voice dictation is not running"
  text="Run /usr/libexec/katze/dictation-setup.sh once to get the speech model, or see: systemctl --user status katze-dictation"
fi
notify-send --transient --app-name="Voice dictation" --icon=audio-input-microphone "$title" "$text"
