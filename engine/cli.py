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
    p = hunt.plan(recs, pts, chains, a.top)
    if not p:
        sys.exit("no corpus records match that protocol type / chain")
    st = db()
    for g in p["goals"]:
        gid = st.add_goal(a.task, g["class"], g["priority"], g["why"], g)
        for it in g["intents"]:
            st.add_intent(gid, it["kind"], it["probe"], it["establishes"])
    st.close()
    print(f"{len(p['goals'])} goals planned from {p['pool_size']} matching records")
    for g in p["goals"]:
        print(f"  {g['priority']:>8.2f}  {g['class']}")


def cmd_next(a):
    st = db()
    intents = st.open_intents(a.task)
    if not intents:
        print("no open intents; every goal is closed. See `report`.")
        return
    for i in intents[:a.n]:
        print(f"[{i['cls']}] {i['kind']}: {i['probe']}")


def cmd_verify(a):
    t = load_task(a.task)
    target = a.target or t["target"]
    v = verifier.verify(target, a.test, a.against or t.get("against"), a.localize, patch=a.patch)
    st = db()
    gid = f"g:{a.task}:{a.class_name}"
    if not st.db.execute("SELECT 1 FROM goal WHERE id=?", (gid,)).fetchone():
        st.add_goal(a.task, a.class_name, a.priority or 0.0, "created by verify")
    st.add_fact(gid, None, f"{a.title}: {v['status']}", json.dumps(v["evidence"])[:4000],
                "observed" if v["poe"] >= 2 else "claimed")
    fid = st.add_finding(gid, a.title, a.class_name, v["poe"], v["status"], v)
    if v["poe"] >= 4:
        st.close_goal(gid, "met")
    st.close()
    print(f"{v['status']}  POE {v['poe']}  finding={fid}")
    print(f"  {v['evidence'].get('why','')}")
    if v["localized_function"]:
        print(f"  causal function: {v['localized_function']}()")
    return 0 if v["poe"] >= 3 else 2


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
    un = st.uncovered_goals(a.task)
    if un:
        print(f"\n{len(un)} goals never closed - an unrun goal is not an absence of the bug:")
        for g in un:
            print(f"  {g['cls']}")
    if a.out:
        json.dump({"summary": s, "findings": st.findings(a.task),
                   "unclosed_goals": [g["cls"] for g in un]}, open(a.out, "w"), indent=2)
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
    p.add_argument("--test", required=True); p.add_argument("--target"); p.add_argument("--against")
    p.add_argument("--localize", action="store_true"); p.add_argument("--priority", type=float)
    p.add_argument("--patch", help="the claimed fix as a diff; POE 4 only if this alone stops the exploit")
    p.set_defaults(fn=cmd_verify)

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
