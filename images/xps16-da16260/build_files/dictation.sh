#!/usr/bin/env bash
# Voice dictation on the NPU or the GPU: Voxtype, and the part of Intel's OpenVINO GenAI SDK it needs.
# Fedora's OpenVINO has no NPU plugin and no GenAI. The driver for the NPU is Fedora's.
# Pinned releases, checked by sha256. To update one, change its version and checksum here,
# and try it first: the SDK has the compiler, which has to suit Fedora's driver and firmware.
set -euxo pipefail

VOXTYPE_VERSION=1.3.2
VOXTYPE_SHA256=aff81e603e7f8b4308d0ecfda1443d266e334489bf01294865a7d7077e621167
OPENVINO_VERSION=2026.5.1.0
OPENVINO_SHA256=82448ac2dd1f89af7e69eb53885ef176ca3aae59e2c23d875fa23271116577b3
# Intel keeps 2026.4.1.0 under 2026.4.1 and 2026.5.1.0 under 2026.5.1
OPENVINO_DIR=${OPENVINO_VERSION%.*}
OPENVINO_DIR=${OPENVINO_DIR%.0}

work=$(mktemp -d)

# The binary with ONNX is the one that has OpenVINO. AVX2, since Panther Lake has no AVX-512.
curl -fsSL --retry 3 -o "$work/voxtype" \
  "https://github.com/peteonrails/voxtype/releases/download/v${VOXTYPE_VERSION}/voxtype-${VOXTYPE_VERSION}-linux-x86_64-onnx-avx2"
echo "${VOXTYPE_SHA256}  $work/voxtype" | sha256sum -c -
install -Dm0755 "$work/voxtype" /usr/bin/voxtype

# The window that "History" in its tray menu opens (GTK 4, which kinoite-main ships).
# Voxtype looks for it next to itself, not in /usr/lib/voxtype
VOXTYPE_WINDOW_SHA256=70fc9eeadb484a900bb7c5a21cdbc8a9d7cdfc1f7449bc857611e38aff8091e1
curl -fsSL --retry 3 -o "$work/voxtype-window" \
  "https://github.com/peteonrails/voxtype/releases/download/v${VOXTYPE_VERSION}/voxtype-${VOXTYPE_VERSION}-linux-x86_64-meetings-gtk4"
echo "${VOXTYPE_WINDOW_SHA256}  $work/voxtype-window" | sha256sum -c -
install -Dm0755 "$work/voxtype-window" /usr/bin/voxtype-meetings-gtk4
# In the layer of the image that only changes with Voxtype
setfattr -n user.component -v katze-voxtype /usr/bin/voxtype-meetings-gtk4

curl -fsSL --retry 3 -o "$work/openvino.tar.gz" \
  "https://storage.openvinotoolkit.org/repositories/openvino_genai/packages/${OPENVINO_DIR}/linux/openvino_genai_ubuntu24_${OPENVINO_VERSION}_x86_64.tar.gz"
echo "${OPENVINO_SHA256}  $work/openvino.tar.gz" | sha256sum -c -
mkdir "$work/sdk"
tar -xzf "$work/openvino.tar.gz" -C "$work/sdk" --strip-components=1 --no-same-owner

# Without the other model formats (but ONNX, for face unlock), the headers and the samples
to=/usr/lib/openvino-genai/runtime/lib/intel64
from=$work/sdk/runtime/lib/intel64
tbb=$work/sdk/runtime/3rdparty/tbb/lib
mkdir -p "$to" /usr/share/licenses/openvino-genai
# libopenvino_genai needs the GGUF reader since 2026.5, though no model here is one
for lib in openvino openvino_c openvino_genai openvino_genai_c openvino_ir_frontend openvino_onnx_frontend openvino_gguf_frontend; do
  # The soname: libopenvino.so.2641 and the like
  soname=$(basename "$(find "$from" -name "lib$lib.so.*" | awk '{ print length, $0 }' | sort -n | head -1 | cut -d' ' -f2-)")
  install -m0755 "$from/$soname" "$to/$soname"
  ln -s "$soname" "$to/lib$lib.so"
done
install -m0755 -t "$to" "$from"/libopenvino_{tokenizers,intel_cpu_plugin,intel_gpu_plugin,intel_npu_plugin}.so \
  "$from"/libopenvino_intel_npu_{compiler,compiler_loader,vm_runtime}.so "$tbb"/libtbb.so.12 "$tbb"/libtbbmalloc.so.2
install -m0644 "$from/cache.json" "$to/"
install -m0644 -t /usr/share/licenses/openvino-genai "$work"/sdk/docs/licensing/* "$work/sdk/runtime/3rdparty/tbb/TBB-LICENSE"

rm -rf "$work"

# dictation-model.sh compiles the user's model again when these change
printf 'voxtype %s\nopenvino-genai %s\n' "$VOXTYPE_VERSION" "$OPENVINO_VERSION" > /usr/share/katze/dictation-versions

# Nothing starts until the user has the model: see dictation-setup.sh
systemctl --global enable katze-dictation.service katze-ydotoold.service
