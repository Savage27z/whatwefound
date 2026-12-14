#!/usr/bin/env python3
"""Generate reports/CORPUS-REPORT.md from data/records.jsonl."""
import json
import os
from collections import Counter, defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
recs = [json.loads(l) for l in open(os.path.join(ROOT, "data/records.jsonl"))]


def money(v):
    return f"${v:,.0f}" if v else "-"


loss_by_class = defaultdict(float)
count_by_class = Counter()
for r in recs:
    c = r["attack_class"]
    count_by_class[c] += 1
    loss_by_class[c] += r.get("loss_usd") or 0

loss_by_chain = defaultdict(float)
cnt_chain = Counter()
for r in recs:
    for ch in r.get("chain") or []:
        cnt_chain[ch] += 1
        loss_by_chain[ch] += (r.get("loss_usd") or 0) / max(1, len(r.get("chain") or []))

years = Counter((r.get("date") or "?")[:4] for r in recs)
replay = Counter(r.get("replay", {}).get("verified", "n/a") for r in recs)
conf = Counter(r.get("confidence") for r in recs)

L = []
A = L.append
A("# Corpus report")
A("")
A(f"- records: **{len(recs)}** ({sum(1 for r in recs if r['kind']=='incident')} incidents, {sum(1 for r in recs if r['kind']=='finding')} findings)")
A(f"- tracked losses: **{money(sum(r.get('loss_usd') or 0 for r in recs))}**")
A(f"- replay status: {', '.join(f'{k} {v}' for k, v in replay.most_common())}")
A(f"- confidence: {', '.join(f'{k} {v}' for k, v in conf.most_common())}")
A("")
A("## Where the money actually went, by attack class")
A("")
A("| class | records | tracked loss |")
A("|---|---:|---:|")
for c, v in sorted(loss_by_class.items(), key=lambda kv: -kv[1])[:30]:
    A(f"| `{c}` | {count_by_class[c]} | {money(v)} |")
A("")
A("## By chain")
A("")
A("| chain | records | tracked loss |")
A("|---|---:|---:|")
for c, v in sorted(cnt_chain.items(), key=lambda kv: -kv[1]):
    A(f"| {c} | {v} | {money(loss_by_chain[c])} |")
A("")
A("## Coverage by year")
A("")
A("| year | records |")
A("|---|---:|")
for y, v in sorted(years.items()):
    A(f"| {y} | {v} |")
A("")
A("## Thin classes (fewer than 3 records)")
A("")
tax = [c["id"] for c in json.load(open(os.path.join(ROOT, "schema/taxonomy.json")))["classes"]]
thin = [c for c in tax if count_by_class[c] < 3]
A(", ".join(f"`{c}`" for c in thin) or "none")
A("")
A("## Most expensive single records")
A("")
A("| loss | date | id | class |")
A("|---:|---|---|---|")
for r in sorted(recs, key=lambda r: -(r.get("loss_usd") or 0))[:25]:
    A(f"| {money(r.get('loss_usd'))} | {r['date']} | `{r['id']}` | `{r['attack_class']}` |")

open(os.path.join(ROOT, "reports/CORPUS-REPORT.md"), "w").write("\n".join(L) + "\n")
print("wrote reports/CORPUS-REPORT.md", len(L), "lines")
