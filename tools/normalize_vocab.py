#!/usr/bin/env python3
"""Normalise `severity` and `protocol_type` to a closed vocabulary.

QA pass 2 found 70 records with inconsistent severity casing and 155 records carrying
36 off-enum protocol types. Both are cheap to fix and expensive to live with: a query
for `protocol_type: dex` misses the 16 records typed `dex-amm`.

Aliases collapse to the nearest existing slot; genuinely new concepts get a slot rather
than being flattened into `other`. Values that no longer exist after this pass are listed
in schema/vocab.json so a future shard cannot quietly reintroduce them.

  python3 tools/normalize_vocab.py [data/records.jsonl]
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VOCAB = json.load(open(os.path.join(ROOT, "schema/vocab.json")))

SEV_ALIAS = VOCAB["severity_aliases"]
PT_ALIAS = VOCAB["protocol_type_aliases"]
SEVS = set(VOCAB["severity"])
PTS = set(VOCAB["protocol_type"])


def main(path):
    rows = [json.loads(l) for l in open(path) if l.strip()]
    sev_fixed = pt_fixed = 0
    unknown = {}
    for r in rows:
        s = r.get("severity")
        if s is not None:
            t = SEV_ALIAS.get(str(s).strip().lower(), str(s).strip().lower())
            if t != s:
                r["severity"] = t
                sev_fixed += 1
        pts = r.get("protocol_type") or []
        new = []
        for p in pts:
            t = PT_ALIAS.get(p, p)
            if t not in PTS:
                unknown[t] = unknown.get(t, 0) + 1
            if t not in new:
                new.append(t)
        if new != pts:
            r["protocol_type"] = new
            pt_fixed += 1
    with open(path, "w") as f:
        for r in rows:
            f.write(json.dumps(r) + "\n")
    print(f"  severity normalised on {sev_fixed} records, protocol_type on {pt_fixed}")
    if unknown:
        print(f"  WARNING: still off-vocabulary: {unknown}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "data/records.jsonl")
