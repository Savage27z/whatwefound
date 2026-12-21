#!/usr/bin/env python3
"""Validate exploit/finding records against schema/exploit.schema.json (stdlib only).

Usage:
  python3 tools/validate.py data/exploits/*.json data/findings/*.jsonl
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TAX = {c["id"] for c in json.load(open(os.path.join(ROOT, "schema/taxonomy.json")))["classes"]}
_VOCAB = json.load(open(os.path.join(ROOT, "schema/vocab.json")))
SEV = set(_VOCAB["severity"])
PTS = set(_VOCAB["protocol_type"])

REQUIRED = [
    "id", "kind", "title", "date", "chain", "attack_class", "impact_class",
    "root_cause", "preconditions", "attack_steps", "detection", "references",
    "source", "confidence",
]
CHAINS = {"ethereum", "bsc", "polygon", "arbitrum", "optimism", "base", "avalanche", "fantom",
          "gnosis", "linea", "scroll", "zksync", "blast", "mantle", "solana", "sui", "aptos",
          "cosmos", "polkadot", "bitcoin", "tron", "near", "starknet", "ton", "other", "off-chain"}
IMPACTS = {"loss-of-funds", "theft", "freeze", "insolvency", "governance-takeover", "mint-inflation",
           "dos", "data-leak", "privilege-escalation", "mev-leak", "no-impact"}
ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{5,90}$")


def records(paths):
    for p in paths:
        with open(p) as f:
            if p.endswith(".jsonl"):
                for line in f:
                    line = line.strip()
                    if line:
                        yield p, json.loads(line)
            else:
                d = json.load(f)
                for r in (d if isinstance(d, list) else d.get("records", [d])):
                    yield p, r


def check(r):
    errs = []
    for k in REQUIRED:
        if k not in r or r[k] in (None, "", [], {}):
            errs.append(f"missing {k}")
    retracts = r.get("retracts")
    if retracts is not None and (not isinstance(retracts, list) or not all(isinstance(x, str) for x in retracts)):
        errs.append("retracts must be a list of record ids")
    if not ID_RE.match(str(r.get("id", ""))):
        errs.append(f"bad id {r.get('id')!r}")
    if r.get("kind") not in ("incident", "finding"):
        errs.append(f"bad kind {r.get('kind')!r}")
    if not re.match(r"^[0-9]{4}-[0-9]{2}(-[0-9]{2})?$", str(r.get("date", ""))):
        errs.append(f"bad date {r.get('date')!r}")
    bad = [c for c in r.get("chain") or [] if c not in CHAINS]
    if bad:
        errs.append(f"bad chain {bad}")
    bad = [c for c in r.get("impact_class") or [] if c not in IMPACTS]
    if bad:
        errs.append(f"bad impact {bad}")
    if r.get("severity") is not None and r["severity"] not in SEV:
        errs.append(f"bad severity {r.get('severity')!r}")
    bad = [p for p in r.get("protocol_type") or [] if p not in PTS]
    if bad:
        errs.append(f"bad protocol_type {bad}")
    ac = r.get("attack_class")
    if ac not in TAX:
        errs.append(f"unknown attack_class {ac!r}")
    for sc in r.get("secondary_classes") or []:
        if sc not in TAX:
            errs.append(f"unknown secondary_class {sc!r}")
    if len(str(r.get("root_cause", ""))) < 80:
        errs.append("root_cause too short (<80 chars)")
    if len(r.get("attack_steps") or []) < 2:
        errs.append("need >=2 attack_steps")
    rep = r.get("replay") or {}
    if rep.get("verified") not in (None, "ran", "compiled", "unverified", "not-applicable"):
        errs.append(f"bad replay.verified {rep.get('verified')!r}")
    det = r.get("detection") or {}
    if not det.get("code_signals") or not det.get("questions"):
        errs.append("detection needs code_signals and questions")
    return errs


def main(paths):
    seen, dup, bad, total = {}, [], 0, 0
    for path, r in records(paths):
        total += 1
        errs = check(r)
        if r.get("id") in seen:
            dup.append((r.get("id"), seen[r.get("id")], path))
        else:
            seen[r.get("id")] = path
        if errs:
            bad += 1
            print(f"FAIL {os.path.basename(path)}::{r.get('id')}: " + "; ".join(errs[:6]))
    for d in dup:
        print(f"DUP  {d[0]} ({d[1]} vs {d[2]})")
    print(f"\n{total} records, {len(seen)} unique ids, {bad} invalid, {len(dup)} duplicates")
    return 1 if bad or dup else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or ["data"]))
