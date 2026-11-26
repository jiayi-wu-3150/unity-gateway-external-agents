"""Simplest possible external agent for testing Databricks Unity Gateway.

One tool (order status lookup), two OpenAI-compatible endpoints, bearer-token auth,
and a request log so we can see exactly what the gateway sends.
"""
import json
import os
import re
import time

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

TOKEN = os.environ["AGENT_TOKEN"]
ORDERS = {"A100": "shipped, ETA 2026-11-27", "A200": "delayed, waiting on part P-77", "A300": "delivered"}
LOG = []  # last 50 requests, auth redacted
TOTAL = {"requests": 0}  # all non-debug requests ever received

app = FastAPI()


def agent(text: str) -> str:
    m = re.search(r"\b([A-Z]\d{3})\b", text or "")
    if m:
        return f"[acme-ops-agent] Order {m.group(1)}: {ORDERS.get(m.group(1), 'not found')}."
    return "[acme-ops-agent] Hi! Ask me about an order, e.g. A100."


@app.middleware("http")
async def auth_and_log(request: Request, call_next):
    body = await request.body()
    headers = {k: ("<redacted>" if k.lower() == "authorization" else v) for k, v in request.headers.items()}
    LOG.append({"ts": time.strftime("%H:%M:%S"), "path": request.url.path, "headers": headers,
                "body": body.decode("utf-8", "replace")[:2000]})
    del LOG[:-50]
    if not request.url.path.startswith("/debug"):
        TOTAL["requests"] += 1
    if request.url.path != "/health" and request.headers.get("authorization") != f"Bearer {TOKEN}":
        return JSONResponse({"error": {"message": "bad or missing bearer token"}}, status_code=401)
    return await call_next(request)


@app.get("/health")
def health():
    return {"ok": True}


@app.get("/debug/requests")
def debug_requests():
    """What the gateway actually sent us: total count + last 50 requests (auth header redacted)."""
    return {"total_requests": TOTAL["requests"], "recent": LOG}


@app.post("/v1/chat/completions")
async def chat(request: Request):
    req = await request.json()
    user = [m.get("content") for m in req.get("messages", []) if m.get("role") == "user"]
    answer = agent(user[-1] if user and isinstance(user[-1], str) else "")
    return {"id": f"chatcmpl-{int(time.time() * 1000)}", "object": "chat.completion", "created": int(time.time()),
            "model": req.get("model"),
            "choices": [{"index": 0, "message": {"role": "assistant", "content": answer}, "finish_reason": "stop"}],
            "usage": {"prompt_tokens": 5, "completion_tokens": 10, "total_tokens": 15}}


@app.post("/v1/responses")
async def responses(request: Request):
    req = await request.json()
    inp = req.get("input")
    text = inp if isinstance(inp, str) else json.dumps(inp)
    answer = agent(text)
    return {"id": f"resp_{int(time.time() * 1000)}", "object": "response", "created_at": int(time.time()),
            "status": "completed", "model": req.get("model"),
            "output": [{"type": "message", "id": f"msg_{int(time.time() * 1000)}", "status": "completed",
                        "role": "assistant", "content": [{"type": "output_text", "text": answer, "annotations": []}]}],
            "usage": {"input_tokens": 5, "output_tokens": 10, "total_tokens": 15}}
