#!/usr/bin/env python3
"""Merge record shards into data/records.jsonl + per-record files + stats.

  python3 tools/merge.py shards/*.jsonl shards/*/*.jsonl

Dedupes by id, then by (date, normalised title) and by (date, chain, loss within 2%).
Keeps the record with the richer payload (more filled fields, higher confidence).
"""
import glob
import json
import os
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONF = {"high": 3, "medium": 2, "low": 1}


def norm(s):
    return re.sub(r"[^a-z0-9]+", " ", (s or "").lower()).strip()


def richness(r):
    score = sum(1 for v in r.values() if v not in (None, "", [], {}))
    score += CONF.get(r.get("confidence"), 0)
    score += 2 if r.get("replay", {}).get("verified") == "ran" else 0
    score += len(r.get("attack_steps") or []) + len(r.get("preconditions") or [])
    return score


def load(paths):
    out = []
    for p in paths:
        with open(p) as f:
            if p.endswith(".jsonl"):
                for line in f:
                    line = line.strip()
                    if line:
                        try:
                            out.append(json.loads(line))
                        except json.JSONDecodeError as e:
                            print(f"skip bad line in {p}: {e}")
            elif p.endswith(".json"):
                d = json.load(f)
                out.extend(d if isinstance(d, list) else d.get("records", [d]))
    return out


def main(paths):
    recs = load(paths)
    by_id, dupes = {}, 0
    for r in recs:
        rid = r.get("id")
        if not rid:
            continue
        if rid not in by_id or richness(r) > richness(by_id[rid]):
            if rid in by_id:
                dupes += 1
            by_id[rid] = r
        else:
            dupes += 1

    # near-duplicate collapse across sources
    keys = {}
    merged = []
    for r in sorted(by_id.values(), key=lambda x: -richness(x)):
        k1 = (r.get("date"), norm(r.get("title"))[:60])
        k2 = None
        if r.get("loss_usd"):
            k2 = (r.get("date"), tuple(sorted(r.get("chain") or [])), round(r["loss_usd"] / 50000))
        if k1 in keys or (k2 and k2 in keys):
            dupes += 1
            continue
        keys[k1] = r["id"]
        if k2:
            keys[k2] = r["id"]
        merged.append(r)

    merged.sort(key=lambda r: (r.get("date") or "", r["id"]))
    os.makedirs(os.path.join(ROOT, "data/exploits"), exist_ok=True)
    with open(os.path.join(ROOT, "data/records.jsonl"), "w") as f:
        for r in merged:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    for r in merged:
        with open(os.path.join(ROOT, "data/exploits", r["id"] + ".json"), "w") as f:
            json.dump(r, f, indent=2, ensure_ascii=False)

    stats = {
        "records": len(merged),
        "incidents": sum(1 for r in merged if r.get("kind") == "incident"),
        "findings": sum(1 for r in merged if r.get("kind") == "finding"),
        "loss_usd": sum(r.get("loss_usd") or 0 for r in merged),
        "by_class": Counter(r.get("attack_class") for r in merged).most_common(),
        "by_chain": Counter(c for r in merged for c in (r.get("chain") or [])).most_common(),
        "by_year": sorted(Counter((r.get("date") or "?")[:4] for r in merged).items()),
        "replay": dict(Counter(r.get("replay", {}).get("verified", "n/a") for r in merged)),
    }
    with open(os.path.join(ROOT, "data/stats.json"), "w") as f:
        json.dump(stats, f, indent=2)
    print(f"merged {len(recs)} -> {len(merged)} records ({dupes} duplicates dropped)")
    print(f"loss tracked: ${stats['loss_usd']:,.0f}")
    print("replay:", stats["replay"])


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        args = glob.glob(os.path.join(ROOT, "shards/**/*.jsonl"), recursive=True)
    sys.exit(main(args))
