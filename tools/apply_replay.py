#!/usr/bin/env python3
"""Upgrade corpus records to replay.verified = "ran" from an observed replay run.

Input: a verified.jsonl produced by actually running forge (one line per PoC that went green),
each with at least {path, chain, block, notes, ran: true}.

Matching: by the PoC file path (basename), because ids differ between shards.

  python3 tools/apply_replay.py shards/6/replay/verified.jsonl
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REC = os.path.join(ROOT, "data/records.jsonl")


def main(path):
    ran = {}
    for line in open(path):
        line = line.strip()
        if not line:
            continue
        r = json.loads(line)
        if not r.get("ran"):
            continue
        base = os.path.basename(r.get("path", ""))
        if base:
            ran[base] = r

    recs = [json.loads(l) for l in open(REC)]
    upgraded, caveated = 0, 0
    for rec in recs:
        rep = rec.get("replay") or {}
        base = os.path.basename(rep.get("path") or "")
        hit = ran.get(base)
        if not hit:
            continue
        rep["verified"] = "ran"
        note = hit.get("notes") or ""
        if "CAVEAT" in note.upper():
            caveated += 1
            rep["notes"] = (rep.get("notes") or "") + " | RAN with caveat: " + note
            rec["tags"] = sorted(set((rec.get("tags") or []) + ["replay-caveat"]))
        else:
            rep["notes"] = (rep.get("notes") or "") + " | RAN: " + f"forge test green on {hit.get('chain')} block {hit.get('block')} via {hit.get('rpc_used')}"
        rep["rpc"] = hit.get("rpc_used")
        if hit.get("block") and not rep.get("block"):
            rep["block"] = hit["block"]
        rec["replay"] = rep
        upgraded += 1

    with open(REC, "w") as f:
        for r in recs:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(f"{upgraded} records now replay.verified=ran ({caveated} of them carry a precondition caveat)")


if __name__ == "__main__":
    main(sys.argv[1])
