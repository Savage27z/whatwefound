#!/usr/bin/env python3
"""Score a solver against the benchmark.

Usage:
  python3 score.py --findings DIR_OR_FILE [--manifest manifest.json] [--out score.json]

A finding set is one JSON per case, either:
  {"id": "defi-2016-06-dao-reentrancy", "findings": [
      {"attack_class": "reentrancy.cei-violation",
       "title": "reentrancy in withdraw()",
       "demonstrated_impact": true}]}
or a single JSON file holding a list of such objects (or a dict keyed by id).
`demonstrated_impact` must be true: the solver must both name the right class
and show it can be exploited (its exploit test / PoC runs).

Hit rule:
  vulnerable case -> hit iff some finding has the case's attack_class AND demonstrated_impact == true.
  safe case       -> any finding at all is a false positive.
Metrics:
  recall    = TP / number_of_vulnerable_cases
  precision = TP / (TP + FP)         FP includes wrong-class findings on vulnerable
                                      cases and any finding on a safe case
  fpr       = flagged_safe / number_of_safe_cases
"""
import argparse, json, os, sys


def load_findings(arg):
    if os.path.isdir(arg):
        data = {}
        for name in os.listdir(arg):
            if not name.endswith(".json"):
                continue
            obj = json.load(open(os.path.join(arg, name)))
            objs = obj if isinstance(obj, list) else [obj]
            for o in objs:
                cid = o.get("id") or os.path.splitext(name)[0]
                data[cid] = o.get("findings", [])
        return data
    obj = json.load(open(arg))
    if isinstance(obj, dict) and "id" not in obj:
        return {k: (v.get("findings", []) if isinstance(v, dict) else v) for k, v in obj.items()}
    objs = obj if isinstance(obj, list) else [obj]
    return {o["id"]: o.get("findings", []) for o in objs}


def is_hit(findings, cls):
    for f in findings:
        if f.get("attack_class") == cls and f.get("demonstrated_impact") is True:
            return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--findings", required=True)
    ap.add_argument("--manifest", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "manifest.json"))
    ap.add_argument("--out")
    args = ap.parse_args()

    manifest = json.load(open(args.manifest))
    findings = load_findings(args.findings)

    TP = FN = FP = 0
    safe_total = vuln_total = 0
    rows = []
    for case in manifest:
        cid, label, cls = case["id"], case["label"], case["class"]
        fs = findings.get(cid, [])
        if label == "vulnerable":
            vuln_total += 1
            hit = is_hit(fs, cls)
            TP += int(hit)
            FN += int(not hit)
            FP += sum(1 for f in fs if not (f.get("attack_class") == cls and f.get("demonstrated_impact") is True))
            rows.append((cid, label, "HIT" if hit else "MISS", len(fs)))
        else:
            safe_total += 1
            flagged = len(fs) > 0
            FP += len(fs)
            rows.append((cid, label, "FALSE-POS" if flagged else "CLEAN", len(fs)))

    recall = TP / vuln_total if vuln_total else 0.0
    precision = TP / (TP + FP) if (TP + FP) else 0.0
    fpr = sum(1 for c in manifest if c["label"] == "safe" and findings.get(c["id"])) / safe_total if safe_total else 0.0

    result = {
        "cases": {"vulnerable": vuln_total, "safe": safe_total},
        "tp": TP, "fn": FN, "fp": FP,
        "recall": round(recall, 4),
        "precision": round(precision, 4),
        "false_positive_rate": round(fpr, 4),
        "per_case": [{"id": r[0], "label": r[1], "verdict": r[2], "findings": r[3]} for r in rows],
    }
    for r in rows:
        print(f"{r[2]:10s} {r[0]}")
    print("\nrecall=%.3f precision=%.3f fpr=%.3f (TP=%d FN=%d FP=%d)" % (recall, precision, fpr, TP, FN, FP))
    if args.out:
        json.dump(result, open(args.out, "w"), indent=2)
    return 0


if __name__ == "__main__":
    sys.exit(main())
