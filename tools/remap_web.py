#!/usr/bin/env python3
"""Re-type off-chain web records from the agent's free-text bug_class into web.* taxonomy ids.

The web corpus shard predates the web.* classes, so its records carried the human class in a
`bug_class` field and were filed under logic.invariant-broken as a catch-all. This moves them to a
real id and keeps the old primary as a secondary so nothing is lost.

  python3 tools/remap_web.py
"""
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REC = os.path.join(ROOT, "data/records.jsonl")
TAX = {c["id"] for c in json.load(open(os.path.join(ROOT, "schema/taxonomy.json")))["classes"]}

MAP = {
    "idor-bola": "web.idor", "idor": "web.idor",
    "ssrf": "web.ssrf",
    "authz-confusion": "web.authz-confusion",
    "otp-2fa-bypass": "web.otp-bypass", "2fa-bypass": "web.otp-bypass",
    "password-reset": "web.password-reset",
    "session-fixation": "web.session-fixation",
    "jwt": "web.jwt",
    "oauth": "web.oauth",
    "graphql": "web.graphql",
    "cache-poisoning": "web.cache-poisoning",
    "crlf-header-injection": "web.crlf-header-injection",
    "host-header-injection": "web.host-header-injection",
    "request-smuggling": "web.request-smuggling",
    "path-traversal": "web.path-traversal",
    "file-upload": "web.file-upload",
    "ssti": "web.ssti",
    "deserialization": "web.deserialization",
    "subdomain-takeover": "web.subdomain-takeover",
    "cloud-storage-exposure": "web.cloud-storage-exposure",
    "leaked-credentials": "web.leaked-credentials",
    "mass-assignment": "web.mass-assignment",
    "business-logic-abuse": "web.business-logic",
    "race-condition": "web.race-condition",
}


def key(s):
    return re.sub(r"[^a-z0-9]+", "-", (s or "").lower()).strip("-")


recs = [json.loads(l) for l in open(REC)]
moved = 0
for r in recs:
    bc = r.get("bug_class") or ""
    target = MAP.get(key(bc))
    if not target or target not in TAX:
        continue
    if r["attack_class"] == target:
        continue
    old = r["attack_class"]
    r["attack_class"] = target
    sec = set(r.get("secondary_classes") or [])
    if old in TAX:
        sec.add(old)
    r["secondary_classes"] = sorted(sec)
    r.pop("bug_class", None)
    moved += 1

with open(REC, "w") as f:
    for r in recs:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
print(f"{moved} records re-typed to web.* classes")
