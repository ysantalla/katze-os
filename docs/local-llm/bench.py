"""Time one reply from a model through OpenVINO GenAI: bench.py <model path> [device] [max tokens]

Prints the load time, the reply, and the tokens per second OpenVINO reports.
"""
import sys
import time

import openvino_genai as g

path = sys.argv[1]
device = sys.argv[2] if len(sys.argv) > 2 else "GPU"
limit = int(sys.argv[3]) if len(sys.argv) > 3 else 120
t = time.time()
pipe = g.LLMPipeline(path, device, CACHE_DIR="cache")
print(f"load {time.time() - t:.1f}s on {device}", flush=True)
history = g.ChatHistory([{"role": "user", "content": "Write a bash function that prints the largest file in a directory. Code only."}])
r = pipe.generate(history, max_new_tokens=limit)
m = r.perf_metrics
print(r.texts[0][:400])
print(f"prompt {m.get_num_input_tokens()} tok | first token {m.get_ttft().mean / 1000:.1f}s | "
      f"reply {m.get_num_generated_tokens()} tok {m.get_throughput().mean:.1f} tok/s")
