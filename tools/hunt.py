#!/usr/bin/env python3
"""Turn the corpus into an exploration plan for one target.

This is the missing half of a hunting loop. A corpus answers "what usually goes wrong";
a loop needs "what do I test next, and how do I know I am done". This emits that:
a goal graph derived from the classes that actually occur for the target's protocol
type and chain, with each goal carrying the concrete probes the corpus already stores
(greps, invariants, questions) plus the precedent records that justify it.

Four node kinds, matching the shape ARTEX uses:

  goal    - one attack class worth establishing or excluding for THIS target
  intent  - one concrete probe (a grep, an invariant, a question) that advances a goal
  fact    - what a run of that probe produced; written back by --record
  finding - a fact that was verified and is reportable

  python3 tools/hunt.py --target ./src --protocol-type lending,vault --chain ethereum \\
      --top 12 --out hunt/
  python3 tools/hunt.py --target ./src --protocol-type dex --record hunt/verdicts.jsonl

Deterministic and offline: no model calls. It ranks by how often a class actually
appears in the corpus, weighted by recorded loss, and prefers classes whose probes are
runnable on source code.
"""
import argparse
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load_records(path):
    with open(path) as f:
        return [json.loads(l) for l in f if l.strip()]


STRUCTURAL = ("design.", "infra.", "mev.")


def score_class(recs, cls, source_only):
    """Rank: frequency first (a class that keeps recurring deserves a probe), then money.

    `source_only` downweights classes that cannot be settled by reading the target's own
    source: a liquidity-crisis or a key-compromise is a system property, and putting it at
    the top of a code audit wastes the auditor's first hour.
    """
    losses = [r.get("loss_usd") or 0 for r in recs]
    worst = max(losses) if losses else 0
    total = sum(losses)
    s = len(recs) * (1.0 + min(total / 1e9, 5.0)) * (1.0 + min(worst / 1e9, 3.0))
    if source_only and cls.startswith(STRUCTURAL):
        s *= 0.15
    return s


STOPWORDS = frozenset((
    "the", "and", "for", "with", "that", "this", "from", "into", "than", "then", "they",
    "them", "their", "there", "here", "have", "has", "had", "was", "were", "are", "is",
    "does", "did", "can", "could", "should", "would", "will", "must", "any", "all", "not",
    "but", "its", "our", "you", "your", "how", "why", "when", "what", "which", "who",
    "one", "two", "per", "via", "use", "used", "using", "get", "got", "make", "made",
))


def task_tokens(task):
    """Words a hunter typed to describe the thesis. Used to steer the ranking."""
    return {w for w in re.findall(r"[a-z][a-z0-9_]{2,}", (task or "").lower())
            if w not in STOPWORDS}


RECORD_TEXT_FIELDS = ("title", "attack_class", "root_cause", "vulnerable_pattern", "fix")


def record_tokens(r):
    blob = " ".join(str(r.get(k) or "") for k in RECORD_TEXT_FIELDS)
    blob += " " + " ".join(str(t) for t in (r.get("tags") or []))
    return task_tokens(blob)


def token_weights(records):
    """Rare words decide, common words barely count.

    Unweighted overlap degenerates: on a large pool some record contains every word of a
    short thesis, several classes tie at 1.00 and the ranking collapses back to frequency.
    Weighting each task word by how few records use it keeps "entropy", "rebuy" or
    "calldata" decisive while "session" and "token" stop swamping the score.
    """
    df = {}
    for r in records:
        for t in record_tokens(r):
            df[t] = df.get(t, 0) + 1
    n = len(records) or 1
    return {t: 1.0 + (n / (1 + d)) for t, d in df.items()}


def affinity(recs, toks, weights=None):
    """Best share of the thesis vocabulary that any precedent for a class also uses."""
    if not toks:
        return 0.0
    if weights:
        total = sum(weights.get(t, 1.0) for t in toks) or 1.0
    else:
        total = float(len(toks))
    best = 0.0
    for r in recs:
        rt = record_tokens(r)
        if not rt:
            continue
        if weights:
            hit = sum(weights.get(t, 1.0) for t in toks if t in rt) / total
        else:
            hit = len(toks & rt) / total
        if hit > best:
            best = hit
    return best


def relevant(records, protocol_types, chains):
    out = []
    for r in records:
        pt = set(r.get("protocol_type") or [])
        ch = set(r.get("chain") or [])
        if protocol_types and not (pt & protocol_types):
            continue
        if chains and not (ch & chains):
            continue
        out.append(r)
    return out


TASK_MATCH_FLOOR = 0.25


def plan(records, protocol_types, chains, top, source_only=True, task=""):
    pool = relevant(records, protocol_types, chains)
    toks = task_tokens(task)
    if not pool and not toks:
        print("no records match that protocol type / chain combination", file=sys.stderr)
        return None
    if not pool:
        known_pt = {p for r in records for p in (r.get("protocol_type") or [])}
        known_ch = {c for r in records for c in (r.get("chain") or [])}
        bad_pt = sorted(protocol_types - known_pt)
        bad_ch = sorted(chains - known_ch)
        if bad_pt or bad_ch:
            print(f"vocabulary not in the corpus: protocol_type {bad_pt} / chain {bad_ch}; "
                  f"known chains include {sorted(known_ch)[:10]}", file=sys.stderr)
        print("no structural records matched; ranking on the thesis text alone", file=sys.stderr)
    weights = token_weights(records)
    # The structural filter is a strong prior but a poor fence: a randomness class that no
    # maintained record carries on this chain is still the right class for "reveal arrives
    # before the open". Admit records whose own text matches the thesis strongly, whatever
    # their protocol type or chain, so the task's words can reach the classes they name.
    seen = {r["id"] for r in pool}
    for r in records:
        if r["id"] in seen or affinity([r], toks, weights) < TASK_MATCH_FLOOR:
            continue
        pool.append(r)
        seen.add(r["id"])
    if not pool:
        print("the thesis matched nothing in the corpus; check the wording", file=sys.stderr)
        return None
    by_class = {}
    for r in pool:
        by_class.setdefault(r["attack_class"], []).append(r)

    goals = []
    for cls, recs in by_class.items():
        recs.sort(key=lambda r: -(r.get("loss_usd") or 0))
        best = recs[0]
        det = best.get("detection") or {}
        intents = []
        for g in det.get("grep") or []:
            intents.append({"kind": "grep", "probe": g, "establishes": "candidate location present"})
        for inv in det.get("invariants") or []:
            intents.append({"kind": "invariant", "probe": inv, "establishes": "property holds or breaks"})
        for q in det.get("questions") or []:
            intents.append({"kind": "question", "probe": q, "establishes": "precondition confirmed"})
        goals.append({
            "class": cls,
            "priority": round(score_class(recs, cls, source_only)
                              * (1.0 + 4.0 * affinity(recs, toks, weights)), 2),
            "affinity": round(affinity(recs, toks, weights), 2),
            "precedents": [r["id"] for r in recs[:5]],
            "occurrences": len(recs),
            "worst_loss_usd": best.get("loss_usd"),
            "why": best.get("root_cause", "")[:400],
            "pattern": (best.get("vulnerable_pattern") or "")[:300],
            "preconditions": (best.get("preconditions") or [])[:4],
            "attack_steps": (best.get("attack_steps") or [])[:5],
            "fix": (best.get("fix") or "")[:300],
            "intents": intents[:6],
            "structural": cls.startswith(STRUCTURAL),
            "state": "open",
        })
    # A class that literally describes the thesis outranks one that is merely frequent:
    # frequency is a tie-breaker once the thesis has named what it is looking for.
    goals.sort(key=lambda g: (g.get("affinity", 0.0) < TASK_MATCH_FLOOR,
                              -g.get("affinity", 0.0), -g["priority"]))
    return {"target_protocol_types": sorted(protocol_types), "chains": sorted(chains),
            "pool_size": len(pool), "goals": goals[:top]}


def emit(plan_obj, outdir):
    os.makedirs(outdir, exist_ok=True)
    json.dump(plan_obj, open(os.path.join(outdir, "plan.json"), "w"), indent=2)

    greps = ["#!/bin/sh", "# probes generated from the corpus; run from the target root",
             "# each grep that hits is a CANDIDATE, not a finding - verify before believing it", ""]
    seen = set()
    for g in plan_obj["goals"]:
        greps.append(f"# {g['class']} (priority {g['priority']}, {g['occurrences']} precedents)")
        for it in g["intents"]:
            if it["kind"] == "grep" and it["probe"] not in seen:
                seen.add(it["probe"])
                greps.append(it["probe"])
        greps.append("")
    open(os.path.join(outdir, "probes.sh"), "w").write("\n".join(greps))
    os.chmod(os.path.join(outdir, "probes.sh"), 0o755)

    md = ["# Hunt plan", "",
          f"Protocol types: {', '.join(plan_obj['target_protocol_types']) or 'any'}  ",
          f"Chains: {', '.join(plan_obj['chains']) or 'any'}  ",
          f"Candidates considered: {plan_obj['pool_size']}", "",
          "Work the goals in order. A goal closes when its probes have been run and either a "
          "verified finding is promoted or the class is excluded for this target, with the reason "
          "written down. Do not skip a goal because it looks unlikely; that belief is what the "
          "priority order already encodes.", ""]
    for i, g in enumerate(plan_obj["goals"], 1):
        md += [f"## {i}. {g['class']}  (priority {g['priority']})", "",
               f"Occurs in {g['occurrences']} corpus records; worst recorded loss "
               f"{'$' + format(int(g['worst_loss_usd']), ',') if g['worst_loss_usd'] else 'unrecorded'}.", "",
               f"**Why it recurs** - {g['why']}", ""]
        if g["pattern"]:
            md += [f"**Shape** - {g['pattern']}", ""]
        if g["preconditions"]:
            md += ["**Preconditions to confirm**"] + [f"- {p}" for p in g["preconditions"]] + [""]
        if g["attack_steps"]:
            md += ["**If confirmed, the attack looks like**"] + [f"- {s}" for s in g["attack_steps"]] + [""]
        md += ["**Probes**"] + [f"- [{it['kind']}] {it['probe']}" for it in g["intents"]] + [""]
        md += [f"**Precedents** - {', '.join(g['precedents'])}", ""]
    open(os.path.join(outdir, "PLAN.md"), "w").write("\n".join(md))


def record(path, verdicts_path):
    """Score a run and write the outcome back, so the loop learns from its own misses."""
    verdicts = [json.loads(l) for l in open(verdicts_path) if l.strip()]
    plan_obj = json.load(open(os.path.join(path, "plan.json")))
    classes = {g["class"] for g in plan_obj["goals"]}
    confirmed = [v for v in verdicts if v.get("verdict") == "confirmed"]
    excluded = [v for v in verdicts if v.get("verdict") == "excluded"]
    unrun = classes - {v["class"] for v in verdicts}
    report = {
        "goals": len(classes),
        "confirmed": len(confirmed),
        "excluded": len(excluded),
        "not_run": sorted(unrun),
        "hit_classes": [v["class"] for v in confirmed],
        "verified_only": all(v.get("evidence") for v in confirmed),
    }
    json.dump(report, open(os.path.join(path, "verdict-summary.json"), "w"), indent=2)
    print(json.dumps(report, indent=2))
    if unrun:
        print(f"\n{len(unrun)} goals were never closed. An unrun goal is not an absence of the bug.",
              file=sys.stderr)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", default=".")
    ap.add_argument("--protocol-type", default="")
    ap.add_argument("--chain", default="")
    ap.add_argument("--top", type=int, default=12)
    ap.add_argument("--out", default="hunt")
    ap.add_argument("--corpus", default=os.path.join(ROOT, "knowledge/records.jsonl"))
    ap.add_argument("--task", default="",
                    help="the thesis in words; its vocabulary steers which classes rank first")
    ap.add_argument("--record", dest="verdicts")
    args = ap.parse_args()

    if not os.path.exists(args.corpus):
        args.corpus = os.path.join(ROOT, "data/records.jsonl")

    if args.verdicts:
        record(args.out, args.verdicts)
        return

    records = load_records(args.corpus)
    pts = {p.strip() for p in args.protocol_type.split(",") if p.strip()}
    chains = {c.strip() for c in args.chain.split(",") if c.strip()}
    plan_obj = plan(records, pts, chains, args.top, task=args.task)
    if not plan_obj:
        sys.exit(1)
    plan_obj["target"] = os.path.abspath(args.target)
    emit(plan_obj, args.out)
    print(f"{len(plan_obj['goals'])} goals from {plan_obj['pool_size']} matching records -> {args.out}/")
    for g in plan_obj["goals"]:
        print(f"  {g['priority']:>8.2f}  {g['class']:36s} {g['occurrences']:>4} precedents")


if __name__ == "__main__":
    main()
