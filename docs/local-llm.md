# Local language models on the XPS

Nothing here is in the image. The first half is what `onuralpszr/xps-fedora` found, noted on 2026-11-26. The second is a
trial on the owner's XPS on 2026-12-17: a coding agent (opencode) worked against gpt-oss-20b on the Arc GPU through
OpenVINO GenAI, with the scripts in [`local-llm/`](local-llm/).

## What xps-fedora found

From `onuralpszr/xps-fedora` (commit `98e8400`), mostly its `docs/local-llm.md`, `packages/ollama/`,
`packages/llama-cpp/` and `tools/ai-local/`, measured there on a DA16260 with **32 GB**. The owner's has 64 GB.

- **The GPU can use at most three quarters of the RAM.** Mesa's Vulkan driver (ANV) gives the integrated GPU a heap of
  3/4 of system memory (`vulkaninfo`, `memoryHeaps[0]`): 23.18 GiB with 32 GB, so about 48 GB here. Model, context
  cache and buffers must fit in it, and what the desktop needs comes out of the rest.
- **Models that fit and work for agents** (llama.cpp b11513, Vulkan, on battery):
  | Use | Model | GPU memory | Speed |
  |---|---|---|---|
  | Agent, 64K context | gpt-oss-20b MXFP4 | 13.2 GB | 27 tokens/s; first reply of an agent in 37 s |
  | Long answers | Qwen3-30B-A3B-Instruct-2507 | 15 to 23 GB | 45 tokens/s on a short context |
  | Coding | Qwen3-Coder-30B-A3B-Instruct | like Qwen3-30B | not measured |
- **On Vulkan here, flash attention and a quantized context cache both slow down as the context grows**: with 14K
  tokens already in it, Qwen3-30B wrote 23 tokens/s with a 16-bit cache and flash attention off, and 2 tokens/s with
  an 8-bit cache and flash attention on. Use `-fa off` and a 16-bit cache, and pay for it in memory.
- **OpenVINO did not work for big models:** GenAI on the GPU ran out of memory loading a 16 GB int4 model (the upload
  briefly needs twice that), and on the NPU a MoE model was still compiling after 15 minutes. Vulkan on the GPU is the
  path for language models; the NPU stays with dictation. With 64 GB this did not hold for a 12.6 GB model: see the
  trial below.
- **The `xe` driver keeps freed GPU pages in a pool** after a model is unloaded (`GPUReclaim` in `/proc/meminfo`,
  14 GB after the 30B model). The kernel takes them back under pressure, but `free` does not count them as available.
- During a reply the server keeps the GPU 100% busy and the CPU near 10%. What decides whether the desktop stays usable
  is memory: keep the model well under the heap and leave several GB for the browser.

### Their packaging

- Ollama 0.40.13 built with a Vulkan backend (`libggml-vulkan` in `/usr/lib/ollama/vulkan`), a system service and a
  sysusers file. Fedora 45 itself has Ollama 0.24.0 (`ollama`, `ollama-vulkan`, `ollama-rocm`) and llama.cpp b9840.
- llama.cpp with Vulkan, OpenVINO (CPU, GPU or NPU; Q4_0 models for the NPU) and ROCm backends.
- `tools/ai-local/ai-local`: starts and stops `llama-server` as a user service with a model from `~/models/gguf`,
  and `ai-load-monitor.py` prints GPU and NPU memory and busy time once a second, without root.

## Trial on the XPS (2026-12-17)

The owner asked to try opencode with a local model, on OpenVINO instead of Ollama. Run on the published image
(`xps16-da16260` `45.20261216`, kernel 7.3.8), profile `katze-xps-performance`, with the desktop and Zed open. Everything lived in
`output/openvino-llm/`, which git ignores, and in the home directory.

### What was used

- **Ollama 0.40.23**, the owner's own install in `~/.local/bin` with a user service
  (`OLLAMA_CONTEXT_LENGTH=65536`, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_IGPU_ENABLE=1`). It found the Arc B390 through
  Vulkan by itself (47.8 GiB heap).
- **OpenVINO GenAI 2026.5.1** from PyPI (`pip install openvino-genai`) in a venv on the image's Python 3.15. The
  image's own copy in `/usr/lib/openvino-genai` has no Python bindings. It listed the CPU, the GPU and the NPU. The
  wheel brings no OpenCL driver, so the GPU went through the image's `intel-opencl` (26.40).
- **opencode 2.5.1**, installed by the owner with mise.
- **Models:** `qwen2.5-coder:32b` (Ollama's GGUF, Q4_K_M, 19.9 GB, dense), and
  [`OpenVINO/gpt-oss-20b-int4-ov`](https://huggingface.co/OpenVINO/gpt-oss-20b-int4-ov) (12.6 GB, a mixture of experts
  that uses about 3.6B parameters per token).

### Results

The prompt was "Write a bash function that prints the largest file in a directory. Code only." unless said otherwise.

| Model | Engine | Load | Memory | Speed |
|---|---|---|---|---|
| qwen2.5-coder:32b | Ollama, Vulkan | 65 s | 28.5 GB on the GPU, 65 of 65 layers | 2.0 tokens/s (67 tokens), on battery |
| qwen2.5-coder:32b | OpenVINO GenAI, GPU, from the same GGUF | 62 s | left 6.5 to 13 GB available of 56, swap emptied | 4.4 tokens/s (54 tokens), 4.2 (300 tokens), charging |
| gpt-oss-20b-int4-ov | OpenVINO GenAI, GPU | 21 s | available memory went from 47.7 to 34.6 GB | 20.2 tokens/s in `bench.py` (300 tokens); 36 to 38 through `serve.py` on short prompts |

- **A dense 32B model is too slow on this GPU with either engine.** Each token reads all 19 GB of weights. The two
  rows are not a clean comparison: the Ollama run was on battery and the OpenVINO runs were charging.
- **gpt-oss-20b reads a long prompt fast and keeps it.** A 9,075-token prompt gave its first token after 3.3 s, and
  after 0.1 s when sent again: the pipeline reuses the part of the prompt it has already read.
- **Speed falls with the context.** Inside opencode, with about 10,000 tokens of instructions and tools in every
  request, the six requests of one task ran at 15 to 17 tokens/s, counting the time to read what was new.
- **Tool calls:** qwen2.5-coder:32b on Ollama's OpenAI endpoint answered a tool request with the call as plain text
  (`tool_calls` empty), which an agent cannot use. gpt-oss-20b writes OpenAI's harmony format, which `serve.py` turns
  into `tool_calls`.
- **opencode worked with gpt-oss-20b.** In a scratch directory with one Python file that had an obvious bug, it read
  the file and named the bug (two requests, 9.3 s and 7.7 s), and in a second run it read, edited and ran the file and
  reported the output (six requests, 1.2 to 11.3 s each). It edited the file and ran `python3` without asking, and
  `--auto` was not given.
- A run with Ollama's flash attention off gave 1.2 tokens/s, but only 32 of 65 layers went to the GPU, since the
  memory of the load before it was not free yet. It says nothing about flash attention.

### Memory: what went wrong twice

- **OpenVINO reads a GGUF whole into the process's memory and then copies it to the GPU**, which is system memory
  too. For the 19.9 GB file the process held 24.4 GB when the copy was still going. Ollama maps the same file from
  disk.
- **The first two loads were killed by the kernel for lack of memory**, with 27 GB and then 46 GB available, while
  the owner's Incus instance (7.5 GB of services) was running. The second time the kernel killed RabbitMQ nine times,
  Java twice and two headless Chrome processes inside the instance before it killed the test. They restarted by
  themselves. It only loaded with the instance stopped (56.5 GB available), and still emptied the swap.
- **A memory limit on the process does not help.** `systemd-run --user --scope -p MemoryMax=32G` was set for the
  second load: what the model takes on the GPU is not charged to the process's cgroup.
- So every later run went through [`guarded.sh`](local-llm/guarded.sh), which kills its command when
  `MemAvailable` drops under 8 GB. With gpt-oss-20b it never came close, with the Incus instance running.
- A model in OpenVINO's own format (`openvino_model.bin`) did not show the double copy: 12.6 GB on disk took about
  13 GB of available memory.
- `CACHE_DIR` got a 22 GB file for the 32B model and a 12 GB one for gpt-oss-20b. The second load of the 32B model,
  with its cache, used as much memory as the first.

### The kit

In [`local-llm/`](local-llm/). The scripts write the compiled model to `./cache`, so run them from one working
directory outside the repository's tracked files, such as `output/openvino-llm/`.

| File | What it does |
|---|---|
| `bench.py <model> [device] [tokens]` | Loads a model and times one reply |
| `chat.py <model> [device]` | A chat in the terminal, with the speed after each reply |
| `serve.py [model] [device] [port]` | An OpenAI-style endpoint on `127.0.0.1:11500` for gpt-oss-20b: `/v1/chat/completions`, streamed or not, with tools, one request at a time |
| `guarded.sh <command...>` | Runs a command and kills it when available memory drops under 8 GB |

```bash
mkdir -p output/openvino-llm && cd output/openvino-llm
python3 -m venv venv && venv/bin/pip install openvino-genai==2026.5.1.0

# The model: every file of the repository. The big one with curl, which resumes; its sha256 is the
# x-linked-etag header of the same URL.
base=https://huggingface.co/OpenVINO/gpt-oss-20b-int4-ov/resolve/main
mkdir gpt-oss-20b-int4-ov && cd gpt-oss-20b-int4-ov
for f in chat_template.jinja chat_template_original.jinja config.json generation_config.json \
    special_tokens_map.json tokenizer_config.json tokenizer.json openvino_model.xml \
    openvino_tokenizer.xml openvino_tokenizer.bin openvino_detokenizer.xml openvino_detokenizer.bin; do
    curl -sSLO "$base/$f"
done
curl -L -C - --retry 50 --retry-all-errors -o openvino_model.bin "$base/openvino_model.bin"
echo "49e73e0793becee91acda2a1cb0914dc6e5a7a7d9ba909670f0c73331994188f  openvino_model.bin" | sha256sum -c -
cd ..

../../docs/local-llm/guarded.sh venv/bin/python ../../docs/local-llm/bench.py gpt-oss-20b-int4-ov GPU 300
../../docs/local-llm/guarded.sh venv/bin/python ../../docs/local-llm/serve.py      # leave it running
```

`hf download` fetched the small files and then wrote nothing of the big one for two and a half minutes, so the trial
used `curl` for it. The trial had every file above; which of them OpenVINO needs was not narrowed down.

opencode finds the server through `~/.config/opencode/opencode.json`:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "openvino": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "OpenVINO (local)",
      "options": { "baseURL": "http://127.0.0.1:11500/v1" },
      "models": {
        "gpt-oss-20b": { "name": "gpt-oss-20b (Arc GPU)", "limit": { "context": 32768, "output": 4096 } }
      }
    }
  }
}
```

```bash
opencode run -m openvino/gpt-oss-20b "Read stats.py and tell me what bug it has."
```

The trial ran it with `--standalone`, so that the owner's running opencode service was left alone. Use it in a
directory with a clean git tree: it edits and runs commands without asking.

### Not tested

- A real repository, a long session, or a context past about 10,000 tokens. The 32,768 limit in the configuration
  is a guess to keep the context cache small, not a measured one.
- Battery: every gpt-oss-20b run was on the charger. Power draw and temperature were not measured.
- gpt-oss-20b on Ollama or llama.cpp on this machine, so nothing here compares the two engines on it.
- The NPU, and the CPU, for language models.
- `chat.py` with a model loaded: only that its calls exist.
- `serve.py` beyond what opencode sent in those two runs: several tool calls in one reply, a reply cut at the token
  limit, two clients at once, a client that leaves in the middle.
- Whether the image's own OpenVINO (`/usr/lib/openvino-genai`, C and C++ only) could serve a model.

### Models Intel publishes for OpenVINO

Seen on Hugging Face (`OpenVINO/`, int4) on 2026-12-17. What matters for speed on this GPU is how many parameters a
token uses, not the model's size. Only gpt-oss-20b was run.

| Model | Download | Per token | Notes |
|---|---|---|---|
| gpt-oss-20b | 12.6 GB | 3.6B | Run here |
| Qwen3.6-35B-A3B | 19.4 GB | 3B | Its card says agentic coding; a vision model's layout (`openvino_language_model.bin`), which `LLMPipeline` may not open; thinks before answering by default. The next one to try |
| Qwen3-Coder-Next | 41.7 GB | 3B of 80B | Its card says it is made for coding agents; close to the GPU's 48 GB, so only with little else running |
| Qwen3-Coder-30B-A3B-Instruct | 16.3 GB | 3B | The one xps-fedora lists for coding |
| Qwen3.8-27B | 16.0 GB | 27B, dense | Expect the speed of the 32B model |
| Qwen2.5-Coder-14B-Instruct | 8.5 GB | 14B, dense | Same family as the 32B model that wrote its tool calls as text |

## How it would fit Katze OS

Their packages are references to audit, not to install (`CLAUDE.md`, non-goals). Options, best first:

1. **Ollama's own container under rootless Podman**, with `/dev/dri` and its Vulkan backend on, started by a
   `mise` task or a user quadlet that is not enabled by default. The image stays as it is, the version is always
   current, and the models live in the home directory.
2. **OpenVINO GenAI in a venv in the home directory**, as in the trial. Nothing in the image either, and it is what
   was seen working with an agent. Against it: `serve.py` is ours to keep working, it knows one model's output
   format, and each model must exist in OpenVINO's format. OpenVINO Model Server, Intel's own server with an OpenAI
   endpoint, would replace `serve.py` and was not tried.
3. **Fedora's `ollama` and `ollama-vulkan`** in `xps16-da16260`: the least work, but 0.24 is far behind.
4. **llama.cpp in an Incus container with the GPU**, which matches the owner's idea of heavy stacks in Incus with
   resource limits (`CLAUDE.md`, "Incus at boot"), at the cost of more setup. The trial showed that a limit on memory
   does not cover what a model takes on the GPU.

Before choosing between 1 and 2: run gpt-oss-20b through option 1 with `-fa off` and a 16-bit cache, on the charger,
and compare it with the trial's numbers: speed with a 10,000-token context, GPU memory, what is left for the desktop,
and the battery. Check that the container sees the Arc B390 through Vulkan (`vulkaninfo` inside it) and that SELinux
lets it open `/dev/dri`.
