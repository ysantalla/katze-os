#!/usr/bin/env bash
# Compiles the speech model for voice dictation when what compiles it has changed: a new Voxtype,
# OpenVINO or driver in the image, or another device chosen with dictation-setup.sh. Voxtype would
# do it by itself at the first Meta+H, for minutes and without a word. This does it at login, says
# so in a notification that stays in the history, and removes the compiled models nothing reads any more.
# katze-dictation-model.service runs it before the dictation service, and dictation-setup.sh by hand.
set -euo pipefail

name=openvino-whisper-large-v3-turbo-int8-ov
model=${XDG_DATA_HOME:-$HOME/.local/share}/voxtype/models/$name
cache=${XDG_CACHE_HOME:-$HOME/.cache}/voxtype/openvino/$name
stamp=$cache/katze-compiled-for

[[ -e $model/openvino_encoder_model.xml ]] || exit 0

config=${XDG_CONFIG_HOME:-$HOME/.config}/voxtype/config.toml
[[ -e $config ]] || config=/etc/voxtype/config.toml
device=$(sed -n '/^\[openvino\]/,/^\[output\]/ s/^device = "\(.*\)"/\1/p' "$config")

# What a compiled model depends on, as far as we know. If something else changes it, Voxtype
# compiles at the first Meta+H as before, and the older files stay until this next runs.
wanted=$(
  cat /usr/share/katze/dictation-versions
  rpm -q intel-npu-driver intel-npu-firmware intel-opencl
  echo "device ${device:-unknown}"
)
compiled=$(find "$cache" -mindepth 1 ! -name "${stamp##*/}" -print -quit 2> /dev/null)
if [[ -n $compiled && -e $stamp && $(< "$stamp") == "$wanted" ]]; then
  exit 0
fi

notice() { # notice <icon> <title> <text>: replaces the one before, and stays in the history
  local id
  id=$(notify-send --print-id ${shown:+--replace-id="$shown"} --app-name="Voice dictation" --icon="$1" "$2" "$3" 2> /dev/null) || return 0
  shown=$id
}
shown=

echo "Compiling the speech model for ${device:-the default device}: about four minutes for the NPU, seconds for the GPU"
notice audio-input-microphone "Preparing voice dictation" \
  "The speech model is being compiled after an update. It takes about four minutes, and Meta+H works when this notice says so."

# Everything in there was compiled for something else
mkdir -p "$cache"
find "$cache" -mindepth 1 -delete

silence=$(mktemp --suffix=.wav)
trap 'rm -f "$silence"' EXIT
python3 -I -c '
import sys, wave
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
    w.writeframes(bytes(64000))' "$silence"

start=$SECONDS
if ! LD_LIBRARY_PATH=/usr/lib/openvino-genai/runtime/lib/intel64 voxtype transcribe "$silence" > /dev/null; then
  notice dialog-warning "Voice dictation could not be prepared" \
    "Compiling the speech model failed. Meta+H will try again by itself, which takes minutes. See: journalctl --user -u katze-dictation-model"
  exit 1
fi
echo "$wanted" > "$stamp"
echo "Compiled in $((SECONDS - start)) s"
notice audio-input-microphone "Voice dictation is ready" \
  "The speech model was compiled in $((SECONDS - start)) s. Meta+H starts dictating, and Meta+H again writes what you said."
