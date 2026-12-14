#!/usr/bin/env python3
"""The worker: take an open intent, propose a finding, prove or kill it.

This is the piece that makes the engine run without a human in the middle. It does not
contain a model. It shells out to whatever command you give it (`--cmd`), hands that
command one intent plus the target source, and expects JSON back. Then it does the only
part that matters: verifies the claim before the finding is allowed to exist.

Any agent that can read a prompt and print JSON can be the brain:

  python3 engine/worker.py --task t1 --cmd 'llm --model x --prompt-file {prompt}'
  python3 engine/worker.py --task t1 --cmd 'my-agent.sh' --max 5

The command receives the prompt on stdin and must answer with:
  {"class": "...", "title": "...", "claim": "...",
   "test": "test/Exploit.t.sol",          # a test it wrote in the target
   "patch": "fixes/x.patch",              # the fix it claims, optional but needed for POE 4
   "tvl_at_risk": 1234}

A finding with no test, or a test that passes on the untouched target, is discarded here
rather than being forwarded to a human as a maybe.
"""
import argparse
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

import store as store_mod  # noqa: E402
import verifier  # noqa: E402

DB = os.environ.get("HUNT_DB", os.path.join(ROOT, "hunt", "hunt.db"))

PROMPT = """You are auditing a Solidity target for one specific defect class.

## Goal
class: <<CLS>>
why it recurs: <<WHY>>
shape: <<PATTERN>>
preconditions: <<PRECOND>>
if real, the attack looks like: <<STEPS>>
known fixes: <<FIX>>
precedents: <<PRECEDENTS>>

## Probe to run
<<PROBES>>

## Target root
<<TREE>>

## What to return
Either {"class": "<<CLS>>", "title": "...", "claim": "...", "test": "test/Exploit.t.sol"} after you have
written a test that FAILS on this code because the exploit works, or {"class": "<<CLS>>", "refuted": "...",
"method": "..."} if you could not make it pay. A test that passes on untouched code is not evidence.

If you can state the exact fix, write it as a unified diff and return "patch": "<path relative to target>".
Return only JSON.
"""


def build_prompt(intent, goal, target):
    g = goal[0]
    out = PROMPT
    for token, val in {
        "<<CLS>>": g.get("cls", intent["cls"]),
        "<<WHY>>": (g.get("why") or "")[:600],
        "<<PATTERN>>": (g.get("pattern") or "")[:400],
        "<<PRECOND>>": "; ".join(g.get("preconditions") or []),
        "<<STEPS>>": "; ".join(g.get("attack_steps") or []),
        "<<FIX>>": (g.get("fix") or "")[:300],
        "<<PRECEDENTS>>": ", ".join(g.get("precedents") or []),
        "<<PROBES>>": intent["probe"],
        "<<TREE>>": target,
    }.items():
        out = out.replace(token, str(val))
    return out


def tree_snapshot(target, limit=24000):
    out = []
    for dp, _, fs in os.walk(os.path.join(target, "src")):
        for f in sorted(fs):
            if f.endswith(".sol"):
                p = os.path.join(dp, f)
                out.append(f"\n// ==== {os.path.relpath(p, target)} ====\n" + open(p).read())
    return "".join(out)[:limit]


def run_cmd(cmd, prompt):
    p = subprocess.run(cmd, shell=True, input=prompt, capture_output=True, text=True)
    if p.returncode != 0:
        return None, (p.stderr or p.stdout)[-800:]
    txt = p.stdout.strip()
    if "{" in txt:
        txt = txt[txt.index("{"): txt.rindex("}") + 1]
    try:
        return json.loads(txt), None
    except json.JSONDecodeError as e:
        return None, f"command did not return JSON: {e}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--task", required=True)
    ap.add_argument("--cmd", required=True, help="command that reads a prompt on stdin and prints JSON")
    ap.add_argument("--max", type=int, default=4, help="intents to attempt this pass")
    ap.add_argument("--target")
    args = ap.parse_args()

    taskf = os.path.join(ROOT, "hunt", f"{args.task}.task.json")
    task = json.load(open(taskf)) if os.path.exists(taskf) else {}
    target = args.target or task.get("target")
    if not target or not os.path.isdir(target):
        sys.exit(f"no target for {args.task}")

    st = store_mod.Store(DB)
    intents = st.open_intents(args.task)[: args.max]
    if not intents:
        print("nothing queued")
        return

    goals = {g["id"]: [g] for g in st.goals(args.task, None)}
    accepted = killed = 0
    for it in intents:
        goal = goals.get(it["goal"], [{}])
        prompt = build_prompt(it, goal, target) + "\n\n## Source\n" + tree_snapshot(target)
        st.attempt(it["id"])
        ans, err = run_cmd(args.cmd, prompt)
        if ans is None:
            print(f"[{it['cls']}] worker failed: {err}")
            continue
        if ans.get("refuted"):
            st.add_fact(it["goal"], it["id"], f"refuted: {ans['refuted']}", ans.get("method", ""), "observed")
            st.close_goal(it["goal"], "refuted", reason=ans["refuted"], evidence={"method": ans.get("method")})
            st.close_intent(it["id"])
            print(f"[{it['cls']}] refuted: {ans['refuted'][:90]}")
            continue
        test = ans.get("test")
        if not test or not os.path.exists(os.path.join(target, test)):
            print(f"[{it['cls']}] claim has no runnable test, discarded")
            st.close_intent(it["id"])
            killed += 1
            continue
        patch = ans.get("patch")
        if patch and not os.path.isabs(patch):
            patch = os.path.join(target, patch)
        v = verifier.verify(target, test, None, localize=not patch,
                            patch=patch if patch and os.path.exists(patch) else None)
        fp = f"{ans.get('class')}|{os.path.basename(os.path.abspath(target))}|{v.get('localized_function') or '?'}"
        st.add_finding(it["goal"], ans.get("title", "untitled"), ans.get("class", it["cls"]),
                       v["poe"], v["status"], v, fingerprint=fp, tvl_at_risk=ans.get("tvl_at_risk"))
        st.close_intent(it["id"])
        if v["poe"] >= 4:
            st.close_goal(it["goal"], "met")
            accepted += 1
        else:
            killed += 1
        print(f"[{it['cls']}] {v['status']} POE {v['poe']}")

    st.close()
    print(f"\naccepted {accepted}, killed {killed}. A killed claim cost one verification run, not a submission.")


if __name__ == "__main__":
    main()
