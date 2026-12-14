#!/usr/bin/env python3
"""Build a single-file browsable HTML index of the corpus: reports/corpus.html"""
import html
import json
import os
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
recs = [json.loads(l) for l in open(os.path.join(ROOT, "data/records.jsonl"))]
programs = []
p = os.path.join(ROOT, "data/programs.jsonl")
if os.path.exists(p):
    programs = [json.loads(l) for l in open(p) if l.strip()]

slim = []
for r in recs:
    slim.append({
        "i": r["id"], "t": r["title"], "c": r["attack_class"], "d": r["date"],
        "l": r.get("loss_usd"), "k": r["kind"], "s": r.get("severity"),
        "ch": r.get("chain") or [], "rc": r["root_cause"],
        "vp": (r.get("vulnerable_pattern") or "")[:1200],
        "pre": r.get("preconditions") or [], "st": r.get("attack_steps") or [],
        "fx": r.get("fix") or "", "det": r.get("detection") or {},
        "ref": r.get("references") or [], "cf": r.get("confidence"),
        "rv": (r.get("replay") or {}).get("verified"),
    })

counts = Counter(r["c"] for r in slim)
loss = sum(r.get("loss_usd") or 0 for r in recs)

page = """<!doctype html><html><head><meta charset="utf-8">
<title>web3 exploit corpus</title>
<style>
:root{--bg:#0e1116;--fg:#e6edf3;--dim:#8b949e;--acc:#58a6ff;--card:#161b22;--line:#30363d}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.55 ui-sans-serif,system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
header{padding:20px 24px;border-bottom:1px solid var(--line);display:flex;gap:24px;flex-wrap:wrap;align-items:baseline}
h1{font-size:18px;margin:0;font-weight:650}
.stat{color:var(--dim)}.stat b{color:var(--fg);font-weight:600}
main{display:grid;grid-template-columns:minmax(320px,420px) 1fr;height:calc(100vh - 69px)}
#list{overflow:auto;border-right:1px solid var(--line)}
#detail{overflow:auto;padding:24px 28px}
.ctl{padding:12px;border-bottom:1px solid var(--line);position:sticky;top:0;background:var(--bg)}
input,select{width:100%;padding:8px 10px;background:var(--card);border:1px solid var(--line);color:var(--fg);border-radius:6px;font:inherit}
.row{padding:10px 12px;border-bottom:1px solid var(--line);cursor:pointer}
.row:hover,.row.on{background:var(--card)}
.row .t{font-weight:550;margin-bottom:2px}
.row .m{color:var(--dim);font-size:12px;display:flex;gap:8px;flex-wrap:wrap}
.pill{background:#21262d;border-radius:10px;padding:0 7px;font-size:11px;color:var(--acc)}
h2{font-size:20px;margin:0 0 6px}
h3{font-size:13px;text-transform:uppercase;letter-spacing:.06em;color:var(--dim);margin:22px 0 6px}
code,pre{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:12.5px}
pre{background:var(--card);border:1px solid var(--line);border-radius:8px;padding:12px;overflow:auto;white-space:pre-wrap}
ol,ul{margin:6px 0;padding-left:22px}li{margin:3px 0}
a{color:var(--acc)}
.q{color:var(--dim)}
</style></head><body>
<header><h1>web3 exploit corpus</h1>
<span class="stat"><b>__N__</b> records</span>
<span class="stat"><b>__C__</b> attack classes</span>
<span class="stat"><b>__L__</b> tracked losses</span>
<span class="stat"><b>__P__</b> bounty programs</span>
</header>
<main><div id="list"><div class="ctl">
<input id="q" placeholder="search title, root cause, class...">
<select id="cls"><option value="">all classes</option>__OPTS__</select>
</div><div id="rows"></div></div><div id="detail"><p class="q">Select a record.</p></div></main>
<script>
const D=__DATA__;
const rows=document.getElementById('rows'),q=document.getElementById('q'),cls=document.getElementById('cls'),det=document.getElementById('detail');
let cur=null;
function money(v){return v?'$'+Math.round(v).toLocaleString():'—'}
function esc(s){return (s||'').replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))}
function render(){
  const t=q.value.toLowerCase(), c=cls.value;
  const out=D.filter(r=>(!c||r.c===c)&&(!t||(r.t+' '+r.rc+' '+r.c+' '+r.i).toLowerCase().includes(t)));
  rows.innerHTML=out.slice(0,600).map(r=>`<div class="row" data-i="${r.i}">
    <div class="t">${esc(r.t)}</div>
    <div class="m"><span class="pill">${r.c}</span><span>${r.d}</span><span>${money(r.l)}</span><span>${r.ch.join(', ')}</span></div>
  </div>`).join('')||'<p class="q" style="padding:12px">no match</p>';
  [...rows.children].forEach(el=>el.onclick=()=>show(el.dataset.i,el));
}
function show(id,el){
  if(el){[...rows.children].forEach(c=>c.classList.remove('on'));el.classList.add('on')}
  const r=D.find(x=>x.i===id);cur=r;
  det.innerHTML=`<h2>${esc(r.t)}</h2>
   <div class="m stat">${r.c} · ${r.d} · ${r.ch.join(', ')} · ${money(r.l)} · ${r.k} · severity ${r.s||'?'} · confidence ${r.cf||'?'} · replay ${r.rv||'—'}</div>
   <h3>Root cause</h3><p>${esc(r.rc)}</p>
   ${r.vp?`<h3>Vulnerable pattern</h3><pre>${esc(r.vp)}</pre>`:''}
   ${r.pre.length?`<h3>Preconditions</h3><ul>${r.pre.map(x=>`<li>${esc(x)}</li>`).join('')}</ul>`:''}
   <h3>Attack steps</h3><ol>${r.st.map(x=>`<li>${esc(x)}</li>`).join('')}</ol>
   ${r.fx?`<h3>Fix</h3><p>${esc(r.fx)}</p>`:''}
   ${r.det&&r.det.code_signals&&r.det.code_signals.length?`<h3>Code signals</h3><ul>${r.det.code_signals.map(x=>`<li>${esc(x)}</li>`).join('')}</ul>`:''}
   ${r.det&&r.det.grep&&r.det.grep.length?`<h3>Grep</h3><pre>${esc(r.det.grep.join('\\n'))}</pre>`:''}
   ${r.det&&r.det.invariants&&r.det.invariants.length?`<h3>Invariants</h3><ul>${r.det.invariants.map(x=>`<li>${esc(x)}</li>`).join('')}</ul>`:''}
   ${r.det&&r.det.questions&&r.det.questions.length?`<h3>Questions to ask</h3><ul>${r.det.questions.map(x=>`<li>${esc(x)}</li>`).join('')}</ul>`:''}
   ${r.ref.length?`<h3>References</h3><ul>${r.ref.map(u=>`<li><a href="${esc(u)}" target="_blank" rel="noreferrer">${esc(u)}</a></li>`).join('')}</ul>`:''}
   <p class="q" style="margin-top:24px"><code>${r.i}</code></p>`;
  det.scrollTop=0;
}
q.oninput=render;cls.onchange=render;render();
</script></body></html>"""

opts = "".join(f'<option value="{c}">{c} ({n})</option>' for c, n in counts.most_common())
out = (page.replace("__N__", f"{len(recs):,}")
           .replace("__C__", str(len(counts)))
           .replace("__L__", f"${loss/1e9:.1f}B")
           .replace("__P__", str(len(programs)))
           .replace("__OPTS__", opts)
           .replace("__DATA__", json.dumps(slim, ensure_ascii=False)))
with open(os.path.join(ROOT, "reports/corpus.html"), "w") as f:
    f.write(out)
print("wrote reports/corpus.html", f"{len(out)/1e6:.2f} MB")
