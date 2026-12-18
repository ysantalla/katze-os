"""An OpenAI-style chat endpoint for gpt-oss-20b on OpenVINO GenAI, enough for a coding agent.

    serve.py [model dir] [device] [port]      defaults: gpt-oss-20b-int4-ov GPU 11500

Serves POST /v1/chat/completions (streaming or not, with tools) and GET /v1/models on 127.0.0.1.
One request at a time. gpt-oss writes in OpenAI's harmony format, which this turns into
content, reasoning_content and tool_calls.
"""
import json
import re
import sys
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import openvino_genai as g

MODEL_DIR = sys.argv[1] if len(sys.argv) > 1 else "gpt-oss-20b-int4-ov"
DEVICE = sys.argv[2] if len(sys.argv) > 2 else "GPU"
PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 11500
NAME = MODEL_DIR.rstrip("/").split("/")[-1].removesuffix("-int4-ov")

print(f"Loading {MODEL_DIR} on {DEVICE}...", flush=True)
pipe = g.LLMPipeline(MODEL_DIR, DEVICE, CACHE_DIR="cache")
tok = pipe.get_tokenizer()
busy = threading.Lock()

# One harmony message: <|channel|>name [to=functions.x] [<|constrain|>json]<|message|>body, up to the next marker.
MESSAGE = re.compile(
    r"<\|channel\|>(?P<channel>\w+)(?P<header>[^<]*(?:<\|constrain\|>[^<]*)?)<\|message\|>"
    r"(?P<body>.*?)(?=<\|end\|>|<\|call\|>|<\|return\|>|<\|start\|>|$)",
    re.S,
)
RECIPIENT = re.compile(r"to=functions\.([\w.-]+)")


def parse(raw):
    """Split the model's raw text into (content, reasoning, tool calls)."""
    content, reasoning, calls = [], [], []
    for m in MESSAGE.finditer(raw):
        to = RECIPIENT.search(m["header"])
        if to:
            calls.append({"name": to[1], "arguments": m["body"].strip()})
        elif m["channel"] == "analysis":
            reasoning.append(m["body"])
        else:
            content.append(m["body"])
    return "".join(content), "".join(reasoning), calls


def text_of(content):
    if isinstance(content, list):
        return "".join(part.get("text", "") for part in content if part.get("type") == "text")
    return content or ""


def for_template(messages):
    """OpenAI messages as the chat template wants them: plain text, tool arguments as objects."""
    out = []
    for message in messages:
        new = {"role": message["role"], "content": text_of(message.get("content"))}
        if message.get("tool_calls"):
            new["tool_calls"] = []
            for call in message["tool_calls"]:
                arguments = call["function"].get("arguments") or "{}"
                if isinstance(arguments, str):
                    try:
                        arguments = json.loads(arguments)
                    except ValueError:
                        pass
                new["tool_calls"].append(
                    {"id": call.get("id"), "type": "function",
                     "function": {"name": call["function"]["name"], "arguments": arguments}}
                )
        if message.get("tool_call_id"):
            new["tool_call_id"] = message["tool_call_id"]
        out.append(new)
    return out


class Collector(g.StreamerBase):
    """Decodes the reply as it grows and hands new content and reasoning to a callback."""

    def __init__(self, emit):
        super().__init__()
        self.emit = emit
        self.tokens = []
        self.sent = [0, 0]
        self.cancelled = False

    def write(self, token):
        self.tokens.extend(token if isinstance(token, list) else [token])
        raw = tok.decode(self.tokens, skip_special_tokens=False)
        content, reasoning, _ = parse(raw)
        for i, (key, text) in enumerate((("content", content), ("reasoning_content", reasoning))):
            text = text.rstrip("�")  # half of a character that the next token completes
            if len(text) > self.sent[i]:
                try:
                    self.emit({key: text[self.sent[i]:]})
                except OSError:
                    self.cancelled = True
                    return g.StreamingStatus.CANCEL
                self.sent[i] = len(text)
        return g.StreamingStatus.RUNNING

    def end(self):
        pass


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def send_json(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.rstrip("/").endswith("/models"):
            self.send_json(200, {"object": "list", "data": [{"id": NAME, "object": "model", "owned_by": "local"}]})
        else:
            self.send_json(404, {"error": {"message": "not found"}})

    def do_POST(self):
        if not self.path.rstrip("/").endswith("/chat/completions"):
            return self.send_json(404, {"error": {"message": "not found"}})
        try:
            req = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            prompt = tok.apply_chat_template(
                for_template(req["messages"]), add_generation_prompt=True, tools=req.get("tools") or None
            )
            ids = tok.encode(prompt, add_special_tokens=False)
        except Exception as error:  # a request this server cannot turn into a prompt
            return self.send_json(400, {"error": {"message": f"{type(error).__name__}: {error}"}})

        cfg = pipe.get_generation_config()
        cfg.max_new_tokens = int(req.get("max_completion_tokens") or req.get("max_tokens") or 4096)
        if req.get("temperature") is not None:
            cfg.do_sample = req["temperature"] > 0
            if cfg.do_sample:
                cfg.temperature = float(req["temperature"])
        if req.get("top_p") is not None:
            cfg.top_p = float(req["top_p"])

        stream = bool(req.get("stream"))
        ident = "chatcmpl-" + uuid.uuid4().hex[:24]
        base = {"id": ident, "object": "chat.completion.chunk", "created": int(time.time()), "model": NAME}

        def chunk(delta, finish=None):
            body = dict(base, choices=[{"index": 0, "delta": delta, "finish_reason": finish}])
            self.wfile.write(b"data: " + json.dumps(body).encode() + b"\n\n")
            self.wfile.flush()

        if stream:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True
            chunk({"role": "assistant", "content": ""})

        collector = Collector(chunk if stream else lambda delta: None)
        started = time.time()
        with busy:
            result = pipe.generate(ids, cfg, collector)
        tokens = collector.tokens or list(result.tokens[0])
        content, reasoning, calls = parse(tok.decode(tokens, skip_special_tokens=False))
        tool_calls = [
            {"index": i, "id": "call_" + uuid.uuid4().hex[:24], "type": "function", "function": call}
            for i, call in enumerate(calls)
        ]
        finish = "tool_calls" if calls else "length" if len(tokens) >= cfg.max_new_tokens else "stop"
        n_in, n_out = int(ids.input_ids.shape[1]), len(tokens)
        usage = {"prompt_tokens": n_in, "completion_tokens": n_out, "total_tokens": n_in + n_out}
        took = time.time() - started
        print(f"{n_in} in, {n_out} out, {took:.1f}s, {n_out / took:.1f} tokens/s, {finish}", flush=True)
        if collector.cancelled:
            return

        try:
            if stream:
                if tool_calls:
                    chunk({"tool_calls": tool_calls})
                chunk({}, finish)
                self.wfile.write(b"data: " + json.dumps(dict(base, choices=[], usage=usage)).encode() + b"\n\n")
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()
            else:
                message = {"role": "assistant", "content": content}
                if reasoning:
                    message["reasoning_content"] = reasoning
                if tool_calls:
                    message["tool_calls"] = [{k: v for k, v in call.items() if k != "index"} for call in tool_calls]
                self.send_json(200, dict(base, object="chat.completion", usage=usage,
                                         choices=[{"index": 0, "message": message, "finish_reason": finish}]))
        except OSError:
            pass


print(f"Serving {NAME} on http://127.0.0.1:{PORT}/v1", flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
