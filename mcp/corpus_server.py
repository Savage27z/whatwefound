#!/usr/bin/env python3
"""MCP server exposing this corpus to an autonomous hunting engine (ARTEX and friends).

Speaks the Model Context Protocol over stdio: newline-delimited JSON-RPC 2.0, no dependencies.
Point an engine at it as a stdio MCP server and its workers can ask:

  corpus_plan      - which attack classes are worth testing on THIS kind of target, ranked
  corpus_search    - free-text / filtered search over 2,700+ records
  corpus_get       - one record in full, including attack_steps and detection recipes
  corpus_probes    - just the greps, invariants and questions for one class
  corpus_stats     - coverage counts, for a worker deciding whether a class is well evidenced

The point is that an engine should not re-derive a bug class from model priors on every task.
It should ask what already went wrong in this kind of protocol, get the precedent ids and the
concrete probes, and spend its budget on the target instead of on recall.

  python3 mcp/corpus_server.py            # stdio; logs to stderr only
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "tools"))

PROTOCOL_VERSION = "2024-11-05"
CORPUS = None
TAXONOMY = None


def corpus():
    global CORPUS
    if CORPUS is None:
        for rel in ("knowledge/records.jsonl", "data/records.jsonl"):
            p = os.path.join(ROOT, rel)
            if os.path.exists(p):
                with open(p) as f:
                    CORPUS = [json.loads(l) for l in f if l.strip()]
                break
        else:
            CORPUS = []
    return CORPUS


def taxonomy():
    global TAXONOMY
    if TAXONOMY is None:
        with open(os.path.join(ROOT, "schema/taxonomy.json")) as f:
            TAXONOMY = [c["id"] for c in json.load(f)["classes"]]
    return TAXONOMY


def brief(r, chars=320):
    return {
        "id": r["id"],
        "title": r.get("title"),
        "kind": r.get("kind"),
        "date": r.get("date"),
        "chain": r.get("chain"),
        "protocol_type": r.get("protocol_type"),
        "attack_class": r.get("attack_class"),
        "severity": r.get("severity"),
        "loss_usd": r.get("loss_usd"),
        "confidence": r.get("confidence"),
        "root_cause": (r.get("root_cause") or "")[:chars],
        "has_runnable_replay": (r.get("replay") or {}).get("verified") in ("ran", "compiled"),
    }


def t_search(a):
    q = (a.get("query") or "").lower()
    limit = int(a.get("limit") or 12)
    out = []
    for r in corpus():
        if a.get("attack_class") and r.get("attack_class") != a["attack_class"]:
            continue
        if a.get("kind") and r.get("kind") != a["kind"]:
            continue
        if a.get("protocol_type") and a["protocol_type"] not in (r.get("protocol_type") or []):
            continue
        if a.get("chain") and a["chain"] not in (r.get("chain") or []):
            continue
        if a.get("min_loss") and (r.get("loss_usd") or 0) < a["min_loss"]:
            continue
        if q:
            hay = " ".join(str(r.get(k, "")) for k in
                           ("title", "root_cause", "vulnerable_pattern", "attack_class", "tags"))
            if q not in hay.lower():
                continue
        out.append(r)
    out.sort(key=lambda r: -(r.get("loss_usd") or 0))
    return {"count": len(out), "results": [brief(r) for r in out[:limit]]}


def t_get(a):
    for r in corpus():
        if r["id"] == a.get("id"):
            return r
    return {"error": f"no record {a.get('id')!r}"}


def t_plan(a):
    import hunt
    pts = {p.strip() for p in (a.get("protocol_type") or "").split(",") if p.strip()}
    chains = {c.strip() for c in (a.get("chain") or "").split(",") if c.strip()}
    p = hunt.plan(corpus(), pts, chains, int(a.get("top") or 10))
    if not p:
        return {"error": "no corpus records match that protocol type and chain"}
    for g in p["goals"]:
        g["intents"] = g["intents"][:4]
        g["attack_steps"] = g["attack_steps"][:3]
        g["preconditions"] = g["preconditions"][:3]
        g["why"] = g["why"][:240]
    return p


def t_probes(a):
    cls = a.get("attack_class")
    hits = [r for r in corpus() if r.get("attack_class") == cls]
    if not hits:
        return {"error": f"no records for class {cls!r}; known classes: {len(taxonomy())}"}
    hits.sort(key=lambda r: -(r.get("loss_usd") or 0))
    greps, invs, qs, signals = [], [], [], []
    for r in hits[:8]:
        d = r.get("detection") or {}
        greps += [g for g in d.get("grep") or [] if g not in greps]
        invs += [i for i in d.get("invariants") or [] if i not in invs]
        qs += [q for q in d.get("questions") or [] if q not in qs]
        signals += [s for s in d.get("code_signals") or [] if s not in signals]
    return {"attack_class": cls, "precedents": [r["id"] for r in hits[:6]],
            "occurrences": len(hits),
            "worst_loss_usd": max((r.get("loss_usd") or 0) for r in hits),
            "code_signals": signals[:8], "grep": greps[:10],
            "invariants": invs[:8], "questions": qs[:8]}


def t_stats(a):
    recs = corpus()
    from collections import Counter
    return {
        "records": len(recs),
        "kinds": dict(Counter(r.get("kind") for r in recs)),
        "classes_used": len({r.get("attack_class") for r in recs}),
        "classes_defined": len(taxonomy()),
        "replay": dict(Counter((r.get("replay") or {}).get("verified") for r in recs)),
        "by_class": dict(Counter(r.get("attack_class") for r in recs).most_common(20)),
        "note": "only replay.verified in {ran, compiled} has been executed; the rest is documentation",
    }


TOOLS = [
    ("corpus_plan", "Rank the attack classes worth testing on a target of this kind, with precedents, "
                    "preconditions and probes. Call this first for any new target.",
     {"type": "object", "properties": {
         "protocol_type": {"type": "string", "description": "comma separated: lending,dex,amm,vault,bridge,wallet,oracle,nft,governance,infra,..."},
         "chain": {"type": "string", "description": "comma separated: ethereum,bsc,solana,base,..."},
         "top": {"type": "integer", "default": 10}}},
     t_plan),
    ("corpus_search", "Search exploit and audit-finding records by text and filters.",
     {"type": "object", "properties": {
         "query": {"type": "string"}, "attack_class": {"type": "string"},
         "protocol_type": {"type": "string"}, "chain": {"type": "string"},
         "kind": {"type": "string", "enum": ["incident", "finding"]},
         "min_loss": {"type": "integer"}, "limit": {"type": "integer", "default": 12}}},
     t_search),
    ("corpus_get", "Read one record in full: root cause, attack steps, fix, detection, replay status.",
     {"type": "object", "properties": {"id": {"type": "string"}}, "required": ["id"]}, t_get),
    ("corpus_probes", "The greps, invariants, code signals and questions accumulated for one attack class.",
     {"type": "object", "properties": {"attack_class": {"type": "string"}}, "required": ["attack_class"]},
     t_probes),
    ("corpus_stats", "Coverage counts, so a worker knows how well evidenced a class is.",
     {"type": "object", "properties": {}}, t_stats),
]


def handle(req):
    method = req.get("method")
    rid = req.get("id")
    if method == "initialize":
        return {"jsonrpc": "2.0", "id": rid, "result": {
            "protocolVersion": PROTOCOL_VERSION,
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "whatwefound-corpus", "version": "1.0.0"}}}
    if method in ("notifications/initialized", "initialized"):
        return None
    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": rid, "result": {"tools": [
            {"name": n, "description": d, "inputSchema": s} for n, d, s, _ in TOOLS]}}
    if method == "tools/call":
        name = (req.get("params") or {}).get("name")
        args = (req.get("params") or {}).get("arguments") or {}
        for n, _, _, fn in TOOLS:
            if n == name:
                try:
                    out = fn(args)
                except Exception as e:  # a failing tool must not kill the server
                    return {"jsonrpc": "2.0", "id": rid, "result": {
                        "isError": True, "content": [{"type": "text", "text": f"{type(e).__name__}: {e}"}]}}
                return {"jsonrpc": "2.0", "id": rid, "result": {
                    "content": [{"type": "text", "text": json.dumps(out, indent=2)}]}}
        return {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": f"unknown tool {name}"}}
    if method == "ping":
        return {"jsonrpc": "2.0", "id": rid, "result": {}}
    if rid is None:
        return None
    return {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": f"unknown method {method}"}}


def serve_http(port):
    """Streamable-HTTP transport, for an engine that runs in another container or host."""
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    class H(BaseHTTPRequestHandler):
        def _send(self, obj, code=200):
            body = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path.rstrip("/") in ("/health", ""):
                self._send({"ok": True, "records": len(corpus()), "tools": [t[0] for t in TOOLS]})
            else:
                self._send({"error": "not found"}, 404)

        def do_POST(self):
            n = int(self.headers.get("Content-Length") or 0)
            try:
                req = json.loads(self.rfile.read(n) or b"{}")
            except json.JSONDecodeError:
                return self._send({"jsonrpc": "2.0", "id": None,
                                   "error": {"code": -32700, "message": "parse error"}}, 400)
            if isinstance(req, list):  # batch
                out = [r for r in (handle(x) for x in req) if r is not None]
                return self._send(out)
            resp = handle(req)
            if resp is None:
                self.send_response(202)
                self.end_headers()
                return
            self._send(resp)

        def log_message(self, *a):
            pass

    ThreadingHTTPServer(("0.0.0.0", port), H).serve_forever()


def main():
    corpus()  # warm the load so the first tool call is fast
    print(f"corpus mcp ready: {len(corpus())} records, {len(TOOLS)} tools", file=sys.stderr)
    if "--http" in sys.argv:
        port = int(sys.argv[sys.argv.index("--http") + 1])
        print(f"serving streamable HTTP on 0.0.0.0:{port}", file=sys.stderr)
        serve_http(port)
        return
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            print("bad json on stdin", file=sys.stderr)
            continue
        resp = handle(req)
        if resp is not None:
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
