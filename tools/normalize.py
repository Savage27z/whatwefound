#!/usr/bin/env python3
"""Normalise shard records into the closed vocabulary before merge.

Fixes the drift that any large multi-author batch accumulates: chain aliases,
attack-class aliases, impact values that ended up in secondary_classes, missing
optional arrays. Never invents content; only renames or drops fields.

  python3 tools/normalize.py shards/*/records.jsonl --out shards/normalized/
"""
import argparse
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TAX = {c["id"] for c in json.load(open(os.path.join(ROOT, "schema/taxonomy.json")))["classes"]}
IMPACTS = {"loss-of-funds", "theft", "freeze", "insolvency", "governance-takeover", "mint-inflation",
           "dos", "data-leak", "privilege-escalation", "mev-leak", "no-impact"}

CHAIN_ALIAS = {
    "offchain": "off-chain", "off_chain": "off-chain", "web2": "off-chain", "cefi": "off-chain",
    "eth": "ethereum", "mainnet": "ethereum", "bnb": "bsc", "binance": "bsc", "bnb-chain": "bsc",
    "polygon-pos": "polygon", "matic": "polygon", "arb": "arbitrum", "op": "optimism", "avax": "avalanche",
    "ftm": "fantom", "xdai": "gnosis", "era": "zksync", "zksync-era": "zksync", "sol": "solana",
    "cosmoshub": "cosmos", "dot": "polkadot", "btc": "bitcoin", "trx": "tron", "hyperevm": "other",
    "hyperliquid": "other", "monad": "other", "ton-chain": "ton",
}
CLASS_ALIAS = {
    "oracle.spot-price-manipulation": "oracle.spot-reserve-manipulation",
    "oracle.price-manipulation": "oracle.spot-reserve-manipulation",
    "access.unprotected-initializer": "access.unprotected-init",
    "reentrancy.cei": "reentrancy.cei-violation",
    "bridge.replay": "bridge.message-replay",
    "logic.rounding": "logic.precision-rounding",
    "logic.accounting": "logic.accounting-error",
    "dos.grief": "dos.griefing",
    "infra.key-compromise-ops": "infra.key-compromise",
    "design.economic": "design.incentive-mismatch",
    "solana.pda": "solana.pda-collision",
    "solana.type-cosplay": "solana.type-cosplay",
    "logic.arbitrary-call": "access.delegatecall-injection",
    "logic.msg-sender-spoofing": "access.missing-modifier",
    "logic.unchecked-call": "logic.unchecked-return",
    "oracle.price-manipulation": "oracle.spot-reserve-manipulation",
}
KIND_ALIAS = {"incident-family": "incident", "family": "incident", "audit": "finding", "contest": "finding"}


def norm(r):
    r = dict(r)
    for key in ("chain", "impact_class", "protocol_type", "secondary_classes", "tags",
                "preconditions", "attack_steps", "references"):
        if isinstance(r.get(key), str):
            r[key] = [r[key]]
    r["chain"] = sorted({CHAIN_ALIAS.get(c, c) for c in (r.get("chain") or [])})
    r["attack_class"] = CLASS_ALIAS.get(r.get("attack_class"), r.get("attack_class"))
    if r["attack_class"] not in TAX:
        for c in r.get("secondary_classes") or []:
            if CLASS_ALIAS.get(c, c) in TAX:
                r["attack_class"] = CLASS_ALIAS.get(c, c)
                break
    sec, drop = [], []
    for c in r.get("secondary_classes") or []:
        c = CLASS_ALIAS.get(c, c)
        if c in IMPACTS:
            if c not in (r.get("impact_class") or []):
                r.setdefault("impact_class", []).append(c)
        elif c in TAX and c != r["attack_class"]:
            sec.append(c)
        else:
            drop.append(c)
    r["secondary_classes"] = sorted(set(sec))
    if drop:
        r["tags"] = sorted(set((r.get("tags") or []) + [d for d in drop]))
    if r.get("kind") in KIND_ALIAS:
        r["tags"] = sorted(set((r.get("tags") or []) + [r["kind"]]))
        r["kind"] = KIND_ALIAS[r["kind"]]
    r["impact_class"] = sorted(set(r.get("impact_class") or []))
    rep = r.get("replay") or {}
    if isinstance(rep.get("verified"), bool):
        # a boolean here means "a PoC exists", which is not verification: nothing was executed
        rep["verified"] = "unverified" if rep["verified"] else "not-applicable"
    if rep.get("verified") not in ("ran", "compiled", "unverified", "not-applicable"):
        rep["verified"] = "unverified"
    r["replay"] = rep
    for k in ("preconditions", "attack_steps", "references", "tags"):
        if not isinstance(r.get(k), list):
            r[k] = []
    d = r.get("detection") or {}
    for k in ("code_signals", "grep", "invariants", "questions"):
        d[k] = d.get(k) or []
    r["detection"] = d
    return r


def main():
    p = argparse.ArgumentParser()
    p.add_argument("paths", nargs="+")
    p.add_argument("--out", required=True)
    a = p.parse_args()
    os.makedirs(a.out, exist_ok=True)
    total = changed = 0
    for path in a.paths:
        name = os.path.basename(os.path.dirname(path))
        rows = []
        for line in open(path):
            line = line.strip()
            if not line:
                continue
            r = json.loads(line)
            n = norm(r)
            if json.dumps(n, sort_keys=True) != json.dumps(r, sort_keys=True):
                changed += 1
            rows.append(n)
            total += 1
        with open(os.path.join(a.out, f"{name}.jsonl"), "w") as f:
            for r in rows:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(f"{total} records written to {a.out} ({changed} normalised)")


if __name__ == "__main__":
    main()
