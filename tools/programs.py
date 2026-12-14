#!/usr/bin/env python3
"""Query the self-hosted / off-platform bounty program dataset.

  python3 tools/programs.py --min 100000 --chain solana
  python3 tools/programs.py --host self-hosted --sort
"""
import argparse
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def _find(rel):
    for base in ("knowledge", "data"):
        p = os.path.join(ROOT, base, rel)
        if os.path.exists(p):
            return p
    return os.path.join(ROOT, "knowledge", rel)


PATH = _find("programs.jsonl")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--min", type=float, default=0, dest="min_usd")
    p.add_argument("--chain")
    p.add_argument("--host")
    p.add_argument("--text")
    p.add_argument("--limit", type=int, default=100)
    p.add_argument("--sort", action="store_true")
    a = p.parse_args()

    rows = [json.loads(l) for l in open(PATH) if l.strip()]
    if a.chain:
        rows = [r for r in rows if a.chain in r["chains"]]
    if a.host:
        rows = [r for r in rows if r["host"] == a.host]
    if a.text:
        t = a.text.lower()
        rows = [r for r in rows if t in json.dumps(r).lower()]
    rows = [r for r in rows if (r["max_critical_usd"] or 0) >= a.min_usd]
    if a.sort:
        rows.sort(key=lambda r: -(r["max_critical_usd"] or 0))

    for r in rows[: a.limit]:
        cap = f"${r['max_critical_usd']:,}" if r["max_critical_usd"] else r["currency"]
        print(f"{cap:>12}  {r['name']}  [{r['host']}]")
        print(f"              {r['tiers']}")
        print(f"              submit: {r['submit']}  |  {r['url']}")
        if r.get("scope_notes"):
            print(f"              start: {r['scope_notes']}")
    print(f"\n{len(rows)} program(s)")


if __name__ == "__main__":
    main()
