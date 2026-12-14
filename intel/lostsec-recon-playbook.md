# @lostsec_ (coffin) — recon-to-exploitation notes

Source: [x.com/lostsec_](https://x.com/lostsec_) — web/API bug bounty hunter ("between recon and exploitation"), author of `loxs`, and a large payload/tool collection on [GitHub](https://github.com/coffinxp).
Harvest: 60 of ~6,300 posts recovered without login (profiles this size are login-walled; these are the posts the public render and search indexes still expose), plus his GitHub repos and linked articles. Several of his posts are pointers to members-only videos, so where the detail lives behind that I say so instead of inventing it.

---

## 1. The pipeline he actually teaches

His pinned thread is the whole method in one line: *"master the full recon to exploitation process"*. The observable order of operations across his posts:

1. **Watch for new assets, don't rescan the same list.** Certificate Transparency logs in real time, per target, so you see a subdomain the day its cert is issued rather than the day it shows up in someone's recon dump. — [real-time CT monitoring](https://x.com/lostsec_/status/2005509014273302682), [CT tool post](https://x.com/lostsec_/status/2004104121482428519)
2. **Fingerprint with tech detection before fuzzing.** `cat domains.txt | httpx-toolkit -silent -sc -td | grep -Ei "Next\.js|React"`, then run the matching Nuclei templates against only those hosts. This is how he turns a 5-figure subdomain list into a target list. — [post](https://x.com/lostsec_/status/1999372431023329660)
3. **Crawl for parameters, then filter by pattern, then fire one class at a time.** `gau` → `gf` patterns (`xss`, `sqli`, `ssrf`, `redirect`) → `kxss`/`dalfox` or his own scanner. — [XSS one-liner](https://x.com/lostsec_/status/1978771132602843183), [custom gf patterns](https://x.com/lostsec_/status/1807634962986000638)
4. **Treat GitHub as reconnaissance, not just code hosting.** Dorking for secrets, API keys and config files, plus `.git` exposure automation. — [post](https://x.com/lostsec_/status/1928017113400115537), [dorking script + Nuclei template for mass SQLi](https://x.com/lostsec_/status/1913136808574984539)
5. **Check the front end as an attack surface too.** Image/SVG upload, PDF rendering, and admin panels that render user content later (blind XSS) are all in his rotation.

## 2. High-yield classes he keeps working

- **Leaked Google API keys are worse than people think** — a valid key gets you Gemini usage billed to the victim, and the keys surface from JS bundles and GitHub. He built a panel to *use* discovered keys; the transferable lesson is that key validation (does it still work, what scope) is the finding, not the string match. — [post](https://x.com/lostsec_/status/2042994412251418991), [hunting challenge](https://x.com/lostsec_/status/2043001098198507974), [why it matters](https://x.com/lostsec_/status/2044036626276638907)
- **403 bypass is its own discipline.** He collected the techniques that consistently work rather than the ones that only work in lab writeups. — [post](https://x.com/lostsec_/status/1918155125882867767)
- **CRLF injection** — and the important detail: his Nuclei template found CRLF with **GBK-encoding payloads** where `crlfuzz` found one target. Different encodings defeat different filters. — [post](https://x.com/lostsec_/status/1884187864336064830)
- **CORS**: check with curl before opening Burp, and prove it against a *sensitive* endpoint, because a permissive header on a public endpoint is not a valid report. — [curl check](https://x.com/lostsec_/status/1855466821790404902), [PoC script](https://x.com/lostsec_/status/2003369377463435332)
- **Header injection**: `X-Forwarded-Host: http://evil.com"><img src/onerror=prompt(document.cookie)>` plus SQLi/time-based variants in `X-Forwarded-For` — one payload set, three bug classes. — [post](https://x.com/lostsec_/status/1856174139398336612)
- **Stored/blind XSS through image metadata**: upload payloads in EXIF, and when an internal tool renders the image, the callback fires. He reports the callback, then escalates to ATO/RCE if the panel has logins. — [blind XSS via EXIF](https://x.com/lostsec_/status/1972170377603568070), [payload repo](https://x.com/lostsec_/status/1813901385345429870)
- **SVG upload chains**: XSS + open redirect + full SSRF from one file. — [post](https://x.com/lostsec_/status/1839543226719445053)
- **PDF rendering bugs**: PDF XSS in webmail, and PDF.js arbitrary JS execution (CVE-2024-4367) with a real-site PoC. — [PDF XSS](https://x.com/lostsec_/status/1808161963974787138), [pdFExploits repo](https://github.com/coffinxp/pdFExploits)
- **Punycode account takeover** — his video was followed by five subscribers landing valid reports within days; note he also published a no-punycode-domain variant because buying the homograph domain is the friction. — [post](https://x.com/lostsec_/status/1933216958385930443), [alternative PoC](https://x.com/lostsec_/status/2004104121482428519)
- **SQLi beyond the single quote.** "90% of people only test with single quotes or basic error-based methods. If they see an error they dig, otherwise they leave — that misses many types." — [post](https://x.com/lostsec_/status/1952993172868743473); custom blind-SQLi exploitation that evades WAF filters — [post](https://x.com/lostsec_/status/1800030441686401071)
- **IIS as a target type**, not a footnote: recon → advanced fuzzing, end to end. — [article](https://x.com/lostsec_/status/2025073696969494663)
- **WordPress endpoint lists** are still profitable, specifically for the endpoints nobody enumerates. — [post](https://x.com/lostsec_/status/1784607321253159258)
- **Jenkins CVE-2024-23897**: default Nuclei templates returned nothing; modifying them is what produced the RCE hit. Lesson: a CVE being "covered" by a template does not mean the template works. — [post](https://x.com/lostsec_/status/1783022754788458573)
- **WAF-aware fuzzing**: his ffuf one-liners for information disclosure where default wordlists get blocked. — [post](https://x.com/lostsec_/status/1835667315150508043)

## 3. The chaining rule (his most repeated one)

**A bug is worth what you can chain it into.** On CVE-2025-4123 hitting a large share of HackerOne/Bugcrowd programs: *"make sure to report by showing XSS and SSRF PoC if possible, otherwise it goes N/A due to open redirect."* — [post](https://x.com/lostsec_/status/1930979469914694063)

Same rule applied to IDOR, where he documents a corporate booking portal exposing millions of users — the finding is the user population and the payment/bank data, not the endpoint. — [writeup](https://x.com/lostsec_/status/1944034653939130412)

## 4. His tooling, if you want the mechanical version

| repo | what it is |
|---|---|
| [coffinxp/loxs](https://github.com/coffinxp/loxs) | Python scanner for LFI, open redirect, XSS, SQLi, CRLF — the five classes he finds most; multi-threaded with HTML reporting |
| [coffinxp/payloads](https://github.com/coffinxp/payloads) | his live payload list for hunting |
| [coffinxp/img-payloads](https://github.com/coffinxp/img-payloads) | filename/image payload list for upload-based XSS, HTMLi, LFI, SQLi |
| [coffinxp/pdFExploits](https://github.com/coffinxp/pdFExploits) | PDF abuse PoCs: calculator RCE, cookie exposure, domain popup, PDF.js CVE-2024-4367 |
| [coffinxp/GFpattren](https://github.com/coffinxp/GFpattren) | custom `gf` patterns (SQLi-focused) |
| [coffinxp/nuclei-templates](https://github.com/coffinxp/nuclei-templates) | his modified templates, incl. the CRLF/GBK one and the mass-SQLi dork template |

## 5. Ethics and platform notes

- He explicitly does not deface or "prove it" destructively: the joke post about "hacked the site and defaced the front page to show you the bug" is satire about what *not* to do. — [post](https://x.com/lostsec_/status/1785321531918455050)
- On platforms: *"After spending time on various platforms, Immunefi is on another level — they recognize and reward researchers even for low-impact or out-of-scope reports."* — [post](https://x.com/lostsec_/status/1939662990674100651)
- His own channels got hit by mass reporting (GitHub bans, YouTube strikes, LinkedIn restriction) — a reminder that public disclosure of a method brings its own operational risk. — [post](https://x.com/lostsec_/status/1864873616657256921)

---

## Coverage caveat

60 posts out of ~6,300. Much of his teaching is in members-only videos and Medium articles that the posts only link to; those are cited as links, not summarised as if I had read them. Everything above is either his text or code from his public repos.
