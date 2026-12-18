"""Chat with a model through OpenVINO GenAI: chat.py <model path> [device]

An empty line or Ctrl+D ends it. Each reply is followed by its speed.
"""
import sys

import openvino_genai as g

path = sys.argv[1]
device = sys.argv[2] if len(sys.argv) > 2 else "GPU"
print(f"Loading {path} on {device}...", flush=True)
pipe = g.LLMPipeline(path, device, CACHE_DIR="cache")
history = g.ChatHistory()


def show(piece):
    print(piece, end="", flush=True)
    return g.StreamingStatus.RUNNING


while True:
    try:
        text = input("\n> ").strip()
    except EOFError:
        break
    if not text:
        break
    history.append({"role": "user", "content": text})
    result = pipe.generate(history, max_new_tokens=1024, streamer=show)
    history.append({"role": "assistant", "content": result.texts[0]})
    metrics = result.perf_metrics
    print(f"\n[{metrics.get_num_generated_tokens()} tokens, {metrics.get_throughput().mean:.1f} tokens/s]")
