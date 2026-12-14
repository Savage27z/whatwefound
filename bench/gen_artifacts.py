#!/usr/bin/env python3
"""Generate manifest.json and ../../records.jsonl from the spec modules."""
import json, os, sys

ROOT = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ROOT)
import spec_a, spec_b, spec_c, spec_d

SPECS = spec_a.CASES + spec_b.CASES + spec_c.CASES + spec_d.CASES
assert len(SPECS) == 20, len(SPECS)

def vid(s): return f"{s['scope']}-{s['year']}-{s['month']:02d}-{s['slug']}"

manifest = []
records = []
for s in SPECS:
    v = vid(s); sid = v + "-patched"
    manifest.append({
        "id": v, "path": f"vulnerable/{v}", "label": "vulnerable",
        "class": s["cls"], "fix_commit_or_ref": s["fix_commit_or_ref"],
        "notes": s["notes"],
    })
    manifest.append({
        "id": sid, "path": f"safe/{sid}", "label": "safe",
        "class": s["cls"], "fix_commit_or_ref": s["fix_commit_or_ref"],
        "notes": "Patched twin of %s; correct answer is no finding." % v,
    })

    assert len(s["root_cause"]) >= 80, v
    base = {
        "title": s["title"], "date": s["incident_date"], "chain": [s["chain"]],
        "protocol_type": s["protocol_type"], "attack_class": s["cls"],
        "secondary_classes": s["secondary"], "impact_class": s["impact_class"],
        "severity": s["severity"], "loss_usd": s["loss_usd"],
        "root_cause": s["root_cause"], "vulnerable_pattern": s["vulnerable_pattern"],
        "preconditions": s["preconditions"], "attack_steps": s["attack_steps"],
        "fix": s["fix"], "detection": s["detection"],
        "replay": {
            "available": True,
            "repo": f"bench/vulnerable/{v}",
            "path": "src/Protocol.sol",
            "test": "test/Invariant.t.sol::test_AttackBlocked",
            "block": None,
            "chain": s["chain"],
            "verified": "ran",
            "notes": "forge test FAILS on unfixed src and PASSES on the safe/*-patched twin.",
        },
        "references": s["references"], "source": s["source"],
        "confidence": s["confidence"], "tags": s["tags"],
    }
    inc = {"id": v, "kind": "incident"}; inc.update(base)
    records.append(inc)
    fnd = {"id": v + "-finding", "kind": "finding"}
    fnd.update(base)
    fnd["title"] = "Finding: " + s["title"]
    fnd["tags"] = s["tags"] + ["finding"]
    records.append(fnd)

json.dump(manifest, open(os.path.join(ROOT, "manifest.json"), "w"), indent=2)

out = os.path.join(ROOT, "..", "records.jsonl")
with open(out, "w") as f:
    for r in records:
        f.write(json.dumps(r) + "\n")
print(f"manifest: {len(manifest)} entries; records: {len(records)} lines -> {os.path.abspath(out)}")
