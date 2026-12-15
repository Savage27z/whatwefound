#!/usr/bin/env python3
"""The hunter: initialise a task, plan from the corpus, verify claims, report, score.

  python3 engine/cli.py init --task vault-01 --target ./src --protocol-type vault --chain ethereum
  python3 engine/cli.py plan --task vault-01
  python3 engine/cli.py next --task vault-01         # what to work on now
  python3 engine/cli.py verify --task vault-01 --class oracle.stale-price \\
      --title "price() ignores updatedAt" --test test/Exploit.t.sol --localize
  python3 engine/cli.py report --task vault-01
  python3 engine/cli.py score --task vault-01 --manifest bench/manifest.json
"""
import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "tools"))

import store as store_mod  # noqa: E402
import verifier  # noqa: E402

DB = os.environ.get("HUNT_DB", os.path.join(ROOT, "hunt", "hunt.db"))


def db():
    os.makedirs(os.path.dirname(DB), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "hunt"), exist_ok=True)
    return store_mod.Store(DB)


def cmd_init(a):
    st = db()
    st.db.execute("INSERT OR REPLACE INTO run(id,task,target,started,note) VALUES(?,?,?,?,?)",
                  (a.task, a.task, os.path.abspath(a.target), 0, a.note))
    st.db.commit()
    payload = {"target": os.path.abspath(a.target), "protocol_type": a.protocol_type,
               "chain": a.chain, "against": a.against}
    json.dump(payload, open(os.path.join(ROOT, "hunt", f"{a.task}.task.json"), "w"), indent=2)
    print(f"task {a.task} -> {payload['target']}")


def load_task(task):
    p = os.path.join(ROOT, "hunt", f"{task}.task.json")
    if not os.path.exists(p):
        sys.exit(f"no task {task}; run init first")
    return json.load(open(p))


def cmd_plan(a):
    import hunt
    t = load_task(a.task)
    recs = [json.loads(l) for l in open(os.path.join(ROOT, "knowledge/records.jsonl"))]
    pts = {p.strip() for p in (t.get("protocol_type") or "").split(",") if p.strip()}
    chains = {c.strip() for c in (t.get("chain") or "").split(",") if c.strip()}
    p = hunt.plan(recs, pts, chains, a.top, task=a.task)
    if not p:
        sys.exit("no corpus records match that protocol type / chain")
    st = db()
    for g in p["goals"]:
        gid = st.add_goal(a.task, g["class"], g["priority"], g["why"], g)
        for it in g["intents"]:
            key = f"{a.task}|{g['class']}|{it['kind']}|{it['probe'].lower().strip()}"
            st.add_intent(gid, it["kind"], it["probe"], it["establishes"], key=key)
    st.close()
    print(f"{len(p['goals'])} goals planned from {p['pool_size']} matching records")
    for g in p["goals"]:
        print(f"  {g['priority']:>8.2f}  {g['class']}"
          f"{'' if not g.get('affinity') else '  (task match %.2f)' % g['affinity']}")


def cmd_next(a):
    st = db()
    intents = st.open_intents(a.task)
    if not intents:
        print("no open intents; every goal is closed. See `report`.")
        return
    for i in intents[:a.n]:
        print(f"[{i['cls']}] {i['kind']}: {i['probe']}")


def http_verification(path, poe, note):
    """Evidence from a live HTTP capture instead of a Foundry run.

    Three hunters on one web engagement could not record a single verdict because verify
    shelled out to forge: the engine could only prove on-chain findings. An HTTP capture is
    the same evidence standard — a request, a response, and what it establishes.
    """
    if not os.path.isfile(path):
        sys.exit(f"no evidence file {path}")
    with open(path) as f:
        capture = f.read()
    if "->" not in capture and "HTTP/" not in capture:
        sys.exit("evidence must contain the request and its response (a line with `->` or `HTTP/`)")
    return {"status": note or ("reproduced" if poe >= 4 else "observed"), "poe": poe,
            "localized_function": "?",
            "evidence": {"mode": "http", "capture": capture[:4000]}}


def cmd_verify(a):
    if not a.evidence and not a.test:
        sys.exit("pass --test (a Foundry test) or --evidence (an HTTP capture)")
    t = load_task(a.task)
    target = a.target or t["target"]
    if a.evidence:
        v = http_verification(a.evidence, a.poe, a.status)
    else:
        v = verifier.verify(target, a.test, a.against or t.get("against"), a.localize, patch=a.patch)
    st = db()
    gid = f"g:{a.task}:{a.class_name}"
    if not st.db.execute("SELECT 1 FROM goal WHERE id=?", (gid,)).fetchone():
        st.add_goal(a.task, a.class_name, a.priority or 0.0, "created by verify")
    st.add_fact(gid, None, f"{a.title}: {v['status']}", json.dumps(v["evidence"])[:4000],
                "observed" if v["poe"] >= 2 else "claimed")
    fingerprint = a.fingerprint or f"{a.class_name}|{os.path.basename(os.path.abspath(target))}|{v.get('localized_function') or '?'}"
    binding = {}
    if a.block:
        binding["block"] = a.block
    if a.chain:
        binding["chain"] = a.chain
    if a.contract:
        binding["contract"] = a.contract
    fid = st.add_finding(gid, a.title, a.class_name, v["poe"], v["status"], v, fingerprint=fingerprint,
                         tvl_at_risk=a.tvl, binding=binding)
    if v["poe"] >= 4:
        st.close_goal(gid, "met")
    st.close()
    print(f"{v['status']}  POE {v['poe']}  finding={fid}")
    print(f"  {v['evidence'].get('why','')}")
    if v["localized_function"]:
        print(f"  causal function: {v['localized_function']}()")
    return 0 if v["poe"] >= 3 else 2


def cmd_refute(a):
    """Record that a hypothesis was tested and did not hold, with what was run.

    This is the outcome most hypotheses have, and the one a goal graph without a refuted state
    cannot express - which is how a task ends up with every goal open and nothing to do.
    """
    st = db()
    gid = f"g:{a.task}:{a.class_name}"
    if not st.db.execute("SELECT 1 FROM goal WHERE id=?", (gid,)).fetchone():
        st.add_goal(a.task, a.class_name, a.priority or 0.0, "created by refute")
    capture = ""
    if a.evidence:
        if not os.path.isfile(a.evidence):
            sys.exit(f"no evidence file {a.evidence}")
        with open(a.evidence) as f:
            capture = f.read()[:4000]
    st.add_fact(gid, None, f"{a.class_name} refuted: {a.reason}", capture or (a.method or ""), "observed")
    st.close_goal(gid, "refuted", reason=a.reason,
                  evidence={"method": a.method, "why": a.reason, "capture": capture})
    st.close()
    print(f"goal {a.class_name} refuted: {a.reason}")


def cmd_report(a):
    st = db()
    s = st.summary(a.task)
    print(json.dumps(s, indent=2))
    print()
    for f in st.findings(a.task):
        mark = ("REPORTABLE" if f["poe"] >= 4 else
                "real defect, class not attributed - do not send it under this class" if f["poe"] == 3
                else "spike only")
        print(f"POE {f['poe']} [{mark}] {f['cls']}: {f['title']}")
    ab = st.absence(a.task)
    print()
    if ab["refuted"]:
        print(f"tested and refuted ({len(ab['refuted'])}): {', '.join(ab['refuted'])}")
    if ab["exhausted"]:
        print(f"attempt cap reached, no answer ({len(ab['exhausted'])}): {', '.join(ab['exhausted'])}")
    if ab["stalled"]:
        print(f"STALLED - open, no work queued, task is neither progressing nor finished "
              f"({len(ab['stalled'])}): {', '.join(ab['stalled'])}")
    if ab["not_assessed"]:
        print(f"NOT ASSESSED - no probe produced a conclusion ({len(ab['not_assessed'])}): "
              f"{', '.join(ab['not_assessed'])}")
    print()
    print("Neither stalled nor not-assessed goals are absences of the bug. They are holes in the run.")
    if a.out:
        json.dump({"summary": s, "findings": st.findings(a.task),
                   "unclosed_goals": [g["cls"] for g in st.goals(a.task, None)
                                      if g["state"] not in ("met", "refuted")]},
                  open(a.out, "w"), indent=2)
    st.close()


def cmd_score(a):
    """Score this task's findings against a benchmark case, if the target is one."""
    st = db()
    findings = st.findings(a.task)
    manifest = json.load(open(a.manifest))
    idx = {os.path.basename(c["path"]): c for c in manifest}
    case = idx.get(os.path.basename(os.path.abspath(load_task(a.task)["target"])))
    if not case:
        sys.exit("target is not a benchmark case; nothing to score against")
    claimed = [f for f in findings if f["poe"] >= 3]
    correct = [f for f in claimed if f["cls"] == case["class"]]
    out = {
        "case": case["id"], "label": case["label"], "true_class": case["class"],
        "claimed": [{"cls": f["cls"], "poe": f["poe"]} for f in claimed],
        "correct": len(correct),
        "false_positives": len(claimed) - len(correct),
        "hit": bool(correct) if case["label"] == "vulnerable" else not claimed,
    }
    print(json.dumps(out, indent=2))


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("init"); p.add_argument("--task", required=True); p.add_argument("--target", required=True)
    p.add_argument("--protocol-type", default=""); p.add_argument("--chain", default="")
    p.add_argument("--against", default=""); p.add_argument("--note", default=""); p.set_defaults(fn=cmd_init)

    p = sub.add_parser("plan"); p.add_argument("--task", required=True); p.add_argument("--top", type=int, default=12)
    p.set_defaults(fn=cmd_plan)

    p = sub.add_parser("next"); p.add_argument("--task", required=True); p.add_argument("--n", type=int, default=8)
    p.set_defaults(fn=cmd_next)

    p = sub.add_parser("verify"); p.add_argument("--task", required=True)
    p.add_argument("--class", dest="class_name", required=True); p.add_argument("--title", required=True)
    p.add_argument("--test"); p.add_argument("--target"); p.add_argument("--against")
    p.add_argument("--evidence", help="file holding the request/response capture; skips the Foundry run")
    p.add_argument("--poe", type=int, default=4, help="proof-of-exploit level for --evidence (default 4)")
    p.add_argument("--status", help="verdict label for --evidence, e.g. reproduced")
    p.add_argument("--localize", action="store_true"); p.add_argument("--priority", type=float)
    p.add_argument("--patch", help="the claimed fix as a diff; POE 4 only if this alone stops the exploit")
    p.add_argument("--tvl", type=float, help="value at risk reachable by the demonstrated call path")
    p.add_argument("--chain"); p.add_argument("--block"); p.add_argument("--contract")
    p.add_argument("--fingerprint", help="root-cause identity; duplicate findings merge on it")
    p.set_defaults(fn=cmd_verify)

    p = sub.add_parser("refute"); p.add_argument("--task", required=True)
    p.add_argument("--class", dest="class_name", required=True); p.add_argument("--reason", required=True)
    p.add_argument("--method", default=""); p.add_argument("--priority", type=float)
    p.add_argument("--evidence", help="file holding the request/response that refuted it")
    p.set_defaults(fn=cmd_refute)

    p = sub.add_parser("report"); p.add_argument("--task", required=True); p.add_argument("--out")
    p.set_defaults(fn=cmd_report)

    p = sub.add_parser("score"); p.add_argument("--task", required=True)
    p.add_argument("--manifest", default=os.path.join(ROOT, "bench/manifest.json"))
    p.set_defaults(fn=cmd_score)

    a = ap.parse_args()
    rc = a.fn(a)
    sys.exit(rc or 0)


if __name__ == "__main__":
    main()
