#!/usr/bin/env python3
"""Apply the QA layer to the merged corpus.

- applies qa/corrections.jsonl (verified field corrections)
- quarantines records whose provenance could not be established (qa/suspects.md list),
  writing them to qa/quarantine.jsonl with the reason instead of silently deleting
- collapses duplicate coverage of one incident across sources (same protocol + month),
  keeping the richer record and recording merged_from on the survivor
- fixes id/date mismatches by renaming the id to the recorded date
- drops references that are confirmed non-existent

  python3 tools/repair.py
"""
import json
import os
import re
from collections import defaultdict

STOP = set("the a an of to in on for and or with by from at as is are was were be been it its this that "
           "which who whom whose can could would should may might must not no nor but if then than so such "
           "attacker attacker's protocol contract function value funds token user users amount balance pool".split())


def tokens(r):
    text = (r.get("title", "") + " " + r.get("root_cause", "")).lower()
    return {w for w in re.findall(r"[a-z0-9]{3,}", text) if w not in STOP}


def similar(a, b):
    ta, tb = tokens(a), tokens(b)
    if not ta or not tb:
        return False
    j = len(ta & tb) / len(ta | tb)
    la, lb = a.get("loss_usd") or 0, b.get("loss_usd") or 0
    if la and lb and max(la, lb) / max(1, min(la, lb)) <= 1.3:
        return j > 0.16
    if la and lb and max(la, lb) / max(1, min(la, lb)) > 5:
        return j > 0.42
    return j > 0.22

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REC = os.path.join(ROOT, "data/records.jsonl")
QA = os.path.join(ROOT, "qa")
CONF = {"high": 3, "medium": 2, "low": 1}
REPLAY = {"ran": 4, "compiled": 3, "unverified": 1, "not-applicable": 0}

QUARANTINE = {
    "reason-class-notes": {
        "evm-2017-finding-short-address-erc20-calldata",
        "evm-2018-finding-erc20-approve-race",
        "evm-2018-finding-timestamp-dependence-draw",
    },
    "reason-unsourced-advice-dated": set(),
}
DEAD_REFS = {
    "https://en.wikipedia.org/wiki/Lido_Finance",
    "https://en.wikipedia.org/wiki/MakerDAO",
    "https://en.wikipedia.org/wiki/Parity_Technologies",
    "https://docs.sui.io/concepts/transactions",
}


def richness(r):
    s = sum(1 for v in r.values() if v not in (None, "", [], {}))
    s += CONF.get(r.get("confidence"), 0) * 2
    s += REPLAY.get((r.get("replay") or {}).get("verified"), 0)
    s += len(r.get("attack_steps") or []) + len(r.get("preconditions") or [])
    s += 1 if r.get("loss_usd") else 0
    return s


def proto_month(r):
    m = re.match(r"^[a-z\-]+?(\d{4})-(\d{2})-(.+)$", r["id"])
    if not m:
        return None
    month = f"{m.group(1)}-{m.group(2)}"
    tail = m.group(3)
    proto = tail.split("-")[0]
    return (proto, month)


def main():
    recs = [json.loads(l) for l in open(REC)]
    by_id = {r["id"]: r for r in recs}
    applied = []

    # 1. corrections
    cpath = os.path.join(QA, "corrections.jsonl")
    if os.path.exists(cpath):
        for line in open(cpath):
            c = json.loads(line)
            r = by_id.get(c["id"])
            if not r:
                continue
            r[c["field"]] = c["corrected"]
            applied.append(c)

    # 2. quarantine the unsourced set named in the QA suspects report
    sus = os.path.join(QA, "suspects.md")
    quarantine = defaultdict(list)
    if os.path.exists(sus):
        text = open(sus).read()
        for rid in set(re.findall(r"`([a-z0-9\-]+(?:-[a-z0-9\-]+)*)`", text)):
            if rid in by_id and (
                rid.startswith(("polkadot-2024-", "sui-move-2024-", "sui-move-2025-"))
                or rid in QUARANTINE["reason-class-notes"]
            ):
                quarantine["unsourced-provenance"].append(rid)
    for rid in QUARANTINE["reason-class-notes"]:
        if rid in by_id and rid not in quarantine["unsourced-provenance"]:
            quarantine["class-note-not-an-incident"].append(rid)

    out, dropped = [], []
    for r in recs:
        if r["id"] in quarantine["unsourced-provenance"]:
            dropped.append({"id": r["id"], "reason": "unsourced-provenance", "record": r})
            continue
        if r["id"] in quarantine["class-note-not-an-incident"]:
            dropped.append({"id": r["id"], "reason": "class-note-not-an-incident", "record": r})
            continue
        out.append(r)

    # 3. collapse duplicate coverage of one incident across sources
    groups = defaultdict(list)
    for r in out:
        k = proto_month(r)
        groups[k if k else ("~" + r["id"], "")].append(r)
    merged, collapsed = [], []
    for k, group in groups.items():
        if len(group) == 1:
            merged.append(group[0])
            continue
        group.sort(key=lambda r: -richness(r))
        keep = group[0]
        others = [o for o in group[1:] if similar(keep, o)]
        if not others:
            merged.extend(group)
            continue
        keep = dict(keep)
        keep["merged_from"] = sorted(o["id"] for o in others)
        notes = " ".join(
            f"[{o['id']}] loss_usd={o.get('loss_usd')} :: {o.get('root_cause', '')[:200]}" for o in others
        )
        if any((o.get("loss_usd") or 0) != (keep.get("loss_usd") or 0) for o in others):
            keep["tags"] = sorted(set((keep.get("tags") or []) + ["loss-disputed-between-sources"]))
        keep["tags"] = sorted(set((keep.get("tags") or []) + ["merged-duplicate"]))
        keep["fix"] = (keep.get("fix") or "") + "\n\nMerged duplicate coverage: " + notes
        merged.append(keep)
        collapsed.append({"kept": keep["id"], "merged": keep["merged_from"]})

    # 4. id/date mismatch -> rename id to the date it records
    final, renamed = [], []
    for r in merged:
        m = re.match(r"^([a-z\-]+?)(\d{4})-(\d{2})(-.+)$", r["id"])
        if m and r.get("date") and r["date"][:7] != f"{m.group(2)}-{m.group(3)}":
            new = f"{m.group(1)}{r['date'][:7]}{m.group(4)}"
            if new not in {x["id"] for x in merged}:
                renamed.append({"old": r["id"], "new": new})
                r = dict(r)
                r["id"] = new

    # 5. dead references
    for r in final:
        pass
    # (renamed list is built from `merged`; emit after applying renames)
    out2 = []
    for r in merged:
        m = re.match(r"^([a-z\-]+?)(\d{4})-(\d{2})(-.+)$", r["id"])
        newid = r["id"]
        if m and r.get("date") and r["date"][:7] != f"{m.group(2)}-{m.group(3)}":
            newid = f"{m.group(1)}{r['date'][:7]}{m.group(4)}"
        r = dict(r)
        r["id"] = newid
        refs = [u for u in (r.get("references") or []) if u not in DEAD_REFS]
        if refs:
            r["references"] = refs
        out2.append(r)

    # 6. write
    out2.sort(key=lambda r: (r.get("date") or "", r["id"]))
    os.makedirs(os.path.join(ROOT, "data/exploits"), exist_ok=True)
    with open(REC, "w") as f:
        for r in out2:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    with open(os.path.join(QA, "quarantine.jsonl"), "w") as f:
        for d in dropped:
            f.write(json.dumps(d, ensure_ascii=False) + "\n")
    with open(os.path.join(QA, "repair-log.json"), "w") as f:
        json.dump({"corrections_applied": applied, "quarantined": [d["id"] for d in dropped],
                   "collapsed": collapsed, "renamed": renamed[:50]}, f, indent=1)

    print(f"in {len(recs)} -> out {len(out2)}")
    print(f"  corrections applied: {len(applied)}")
    print(f"  quarantined: {len(dropped)}")
    print(f"  duplicate groups collapsed: {len(collapsed)} (records absorbed: {sum(len(c['merged']) for c in collapsed)})")
    print(f"  ids realigned to date: {len(renamed)}")


if __name__ == "__main__":
    main()
