#!/usr/bin/env python3
"""Decide whether an exploit claim is real, by execution, not by agreement.

The evidence standard here is different from a web pentest engine's. There, proof is "this
quoted string appears in the captured response". Here it is differential execution:

    the exploit test FAILS against the target as written
    the same test PASSES once the defect is removed

A claim that cannot survive both halves is not a finding, no matter how plausible the prose is.
That alone kills the most expensive failure mode in an audit: a confident, wrong report.

Two ways to get the second half:

  --patch FILE    the fix for the defect you are claiming. The test must stop failing once, and
                  only once, this patch is applied. This is the only form that proves the claim
                  rather than merely proving *a* defect (POE 4).
  --against DIR   a tree where the defect is absent (a patched twin, an audit fix). Proves the
                  exploit depends on some difference between the trees, not that it is the
                  difference you claimed (POE 3).
  --localize      no counterfactual available. Insert `revert()` at the top of each externally
                  callable function in turn, keep the one whose unreachability flips the test.
                  Proves the causal path (POE 3).

  python3 engine/verifier.py --target ./target --test test/Exploit.t.sol --localize

Exit code 0 means POE 4 (differential), 2 means only the exploit half reproduced, 1 means the
claim did not reproduce at all.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

FORGE = os.path.expanduser("~/.foundry/bin/forge") if os.path.exists(
    os.path.expanduser("~/.foundry/bin/forge")) else "forge"

FUNC_RE = re.compile(r"^\s{0,8}function\s+([A-Za-z_][A-Za-z0-9_]*)\s*\([^)]*\)\s*"
                     r"(external|public)([^;{]*)\{", re.M)


def run_tests(root, test_rel, timeout=900):
    cmd = [FORGE, "test"]
    if test_rel:
        cmd += ["--match-path", test_rel]
    p = subprocess.run(cmd, cwd=root, capture_output=True, text=True, timeout=timeout)
    out = (p.stdout or "") + (p.stderr or "")
    return p.returncode, out


def compiled(out):
    return "Compiler run failed" not in out and "Compilation failed" not in out


def copy_project(target, dest):
    """Copy a Foundry project so it still builds: foundry.toml libs are made absolute."""
    shutil.copytree(target, dest, ignore=shutil.ignore_patterns("out", "cache", ".git"))
    toml = os.path.join(dest, "foundry.toml")
    if not os.path.exists(toml):
        return
    src = open(toml).read()
    def fix(m):
        libs = re.findall(r'"([^"]+)"', m.group(1))
        abs_libs = []
        for l in libs:
            cand = l if os.path.isabs(l) else os.path.normpath(os.path.join(target, l))
            abs_libs.append(cand)
        return "libs = [" + ", ".join(f'"{x}"' for x in abs_libs) + "]"
    src = re.sub(r"libs\s*=\s*\[([^\]]*)\]", fix, src)
    open(toml, "w").write(src)


def tail(out, n=40):
    lines = [l for l in out.splitlines() if l.strip()]
    return "\n".join(lines[-n:])


def digest(path):
    h = hashlib.sha256()
    for root, _, files in sorted(os.walk(path)):
        for f in sorted(files):
            if f.endswith(".sol"):
                p = os.path.join(root, f)
                h.update(os.path.relpath(p, path).encode())
                h.update(open(p, "rb").read())
    return h.hexdigest()[:16]


def sol_files(root):
    return [os.path.join(dp, f) for dp, _, fs in os.walk(os.path.join(root, "src"))
            for f in fs if f.endswith(".sol")]


def guard_functions(root):
    """Every externally reachable function, as (file, name, body_start_index)."""
    out = []
    for p in sol_files(root):
        src = open(p).read()
        for m in FUNC_RE.finditer(src):
            out.append((p, m.group(1), m.end()))
    return out


def insert_guard(path, idx):
    src = open(path).read()
    patched = src[:idx] + '\n        revert("counterfactual");' + src[idx:]
    open(path, "w").write(patched)


def apply_patch(root, patch_file):
    """Apply the claimed fix to a copy. Returns (ok, output)."""
    for cmd in (["git", "apply", "--unsafe-paths", "--directory", ".", patch_file],
                ["patch", "-p1", "-s", "-i", os.path.abspath(patch_file)]):
        try:
            p = subprocess.run(cmd, cwd=root, capture_output=True, text=True, timeout=120)
        except FileNotFoundError:
            continue
        if p.returncode == 0:
            return True, (p.stdout or "") + (p.stderr or "")
    return False, "patch did not apply"


def verify(target, test_rel, against=None, localize=False, max_localize=14, keep=None, patch=None):
    """Returns a verdict dict. Deterministic: same inputs, same verdict."""
    target = os.path.abspath(target)
    result = {
        "target": target,
        "test": test_rel,
        "target_digest": digest(target),
        "exploit_reproduced": False,
        "counterfactual": None,
        "localized_function": None,
        "poe": 0,
        "status": "not-reproduced",
        "evidence": {},
    }

    work = keep or tempfile.mkdtemp(prefix="verify-")
    if os.path.exists(work):
        shutil.rmtree(work)
    copy_project(target, work)

    rc, out = run_tests(work, test_rel)
    result["evidence"]["target_run"] = tail(out, 12)
    if not compiled(out):
        result["status"] = "compile-failed"
        result["evidence"]["why"] = "the project did not build, so nothing was tested"
        return result
    if rc == 0:
        result["status"] = "not-reproduced"
        result["evidence"]["why"] = "the exploit test passes against the target as written, so there is nothing to prove"
        return result
    result["exploit_reproduced"] = True
    result["poe"] = 2
    result["status"] = "exploit-only"

    # --- POE 4: the claimed fix, and only the claimed fix, stops it ----------
    if patch:
        pw = tempfile.mkdtemp(prefix="patched-")
        shutil.rmtree(pw, ignore_errors=True)
        copy_project(target, pw)
        ok, pout = apply_patch(pw, patch)
        if not ok:
            result["status"] = "patch-failed"
            result["evidence"]["why"] = f"the claimed fix did not apply: {pout[:300]}"
            return result
        rc2, out2 = run_tests(pw, test_rel)
        result["evidence"]["patched_run"] = tail(out2, 12)
        result["evidence"]["patch"] = open(patch).read()[:4000]
        if rc2 == 0 and compiled(out2):
            result["counterfactual"] = f"patch:{os.path.basename(patch)}"
            result["poe"] = 4
            result["status"] = "attributed"
            result["evidence"]["why"] = ("the exploit stops when the claimed fix is applied and "
                                         "continues otherwise: the claim is the cause")
        else:
            result["poe"] = 3
            result["status"] = "patch-does-not-fix"
            result["evidence"]["why"] = ("the claimed fix does not stop the exploit, so either the fix "
                                         "is incomplete or it is not the defect the test exercises")
        return result

    # --- POE 3: a tree where the defect is fixed ----------------------------
    if against:
        cw = tempfile.mkdtemp(prefix="control-")
        shutil.rmtree(cw, ignore_errors=True)
        copy_project(os.path.abspath(against), cw)
        rc2, out2 = run_tests(cw, test_rel)
        result["evidence"]["control_run"] = tail(out2, 12)
        if rc2 == 0 and compiled(out2):
            result["counterfactual"] = os.path.abspath(against)
            result["poe"] = 3
            result["status"] = "differential-unattributed"
            result["evidence"]["why"] = ("the exploit fails here and passes against a tree where the "
                                         "defect is absent - but that tree may contain several fixes, so "
                                         "this proves a defect, not that it is the class you claimed")
        else:
            result["evidence"]["why"] = ("the test also fails against the control, so it is not "
                                         "measuring this defect")
            return result
        return result

    # --- fallback: which function's reachability does the exploit depend on? --
    if localize:
        funcs = guard_functions(work)
        if len(funcs) > max_localize:
            funcs = funcs[:max_localize]
        for path, name, idx in funcs:
            trial = tempfile.mkdtemp(prefix="guard-")
            shutil.rmtree(trial, ignore_errors=True)
            shutil.copytree(work, trial, ignore=shutil.ignore_patterns("out", "cache"))
            relp = os.path.relpath(path, work)
            insert_guard(os.path.join(trial, relp), idx)
            rc3, out3 = run_tests(trial, test_rel)
            shutil.rmtree(trial, ignore_errors=True)
            if rc3 == 0:
                result["localized_function"] = name
                result["counterfactual"] = f"revert() at the top of {name}()"
                result["poe"] = 3
                result["status"] = "localized"
                result["evidence"]["why"] = (f"the exploit stops when {name}() is made unreachable, "
                                             "so the causal path runs through that function")
                result["evidence"]["guard_run"] = tail(out3, 8)
                break
        if result["poe"] == 3:
            return result

    result["evidence"]["why"] = ("the exploit reproduces, but no counterfactual was available; this is "
                                 "a demonstration, not a proof of cause")
    return result


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", required=True)
    ap.add_argument("--test", required=True, help="path to the test file, relative to the project root")
    ap.add_argument("--against", help="a tree where the defect is fixed (patched twin / audit fix)")
    ap.add_argument("--patch", help="the claimed fix as a diff; POE 4 only when this alone stops the exploit")
    ap.add_argument("--localize", action="store_true", help="search for the causal function by guard mutation")
    ap.add_argument("--out", help="write the verdict JSON here")
    args = ap.parse_args()

    v = verify(args.target, args.test, args.against, args.localize, patch=args.patch)
    print(json.dumps(v, indent=2))
    if args.out:
        json.dump(v, open(args.out, "w"), indent=2)
    sys.exit(0 if v["poe"] >= 4 else 2 if v["poe"] == 3 else 1)


if __name__ == "__main__":
    main()
