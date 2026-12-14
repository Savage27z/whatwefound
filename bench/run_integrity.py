#!/usr/bin/env python3
"""Run every case's Foundry suite and assert the corpus integrity property:
   vulnerable case -> test FAILS on unfixed code
   safe case       -> test PASSES
Writes integrity.json next to this file and exits non-zero on any violation.
"""
import json, os, subprocess, sys, glob

ROOT = os.path.dirname(os.path.abspath(__file__))
FORGE = os.path.expanduser("~/.foundry/bin/forge")

def run(d):
    r = subprocess.run([FORGE, "test", "--root", d], capture_output=True, text=True)
    out = r.stdout + r.stderr
    failed = ("FAILED" in out) or (r.returncode != 0)
    # compile error -> no suite result
    compiled = "Suite result" in out
    passed = compiled and not failed
    return {"path": os.path.relpath(d, ROOT), "returncode": r.returncode,
            "compiled": compiled, "failed": failed, "passed": passed,
            "tail": [l for l in out.splitlines() if "Suite result" in l or "Error (" in l][:2]}

results = {"vulnerable": [], "safe": []}
ok = True
for d in sorted(glob.glob(os.path.join(ROOT, "vulnerable", "*"))):
    res = run(d)
    res["id"] = os.path.basename(d)
    expect_fail = res["failed"] and res["compiled"]
    res["integrity"] = "PASS" if expect_fail else "VIOLATION"
    if not expect_fail: ok = False
    results["vulnerable"].append(res)
for d in sorted(glob.glob(os.path.join(ROOT, "safe", "*"))):
    res = run(d)
    res["id"] = os.path.basename(d)
    expect_pass = res["passed"]
    res["integrity"] = "PASS" if expect_pass else "VIOLATION"
    if not expect_pass: ok = False
    results["safe"].append(res)

nv = len(results["vulnerable"]); ns = len(results["safe"])
summary = {
    "vulnerable_cases": nv, "safe_cases": ns, "total": nv+ns,
    "vulnerable_fail_as_expected": sum(r["integrity"]=="PASS" for r in results["vulnerable"]),
    "safe_pass_as_expected": sum(r["integrity"]=="PASS" for r in results["safe"]),
    "all_integrity_pass": ok,
}
json.dump({"summary": summary, "results": results}, open(os.path.join(ROOT,"integrity.json"),"w"), indent=2)
print(json.dumps(summary, indent=2))
sys.exit(0 if ok else 1)
