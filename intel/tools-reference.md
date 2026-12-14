# Tools & technique reference

Five resources, each read at the source. What each is, how to install and invoke it, when to reach for it, where it
stops being useful, and the licence/ethics line that governs its use. Everything below is quoted or paraphrased from
the README/docs of the named project; nothing is inferred from a tool's reputation.

---

## 1. Claude-BugHunter — `elementalsouls/Claude-BugHunter`

**What it is.** A *skill bundle* for Claude Code (and OpenCode, Codex CLI, Hermes Agent, Google AntiGravity): 85
`SKILL.md` files, 16 slash commands, "681 disclosed-report patterns (633 now individually cited & auditable) across 24
core vulnerability classes", plus enterprise-identity and perimeter attack matrices. It is not a scanner and not a
binary — it is prompt-side knowledge plus a small deterministic Python engine (`cbh`) that does recon, URL
classification, triage-gate scoring and report drafting. Repo: 38.2k stars, 3.5k forks, created 2026-05-05, MIT (code)
+ CC BY 4.0 (content). Author: Sachin Sharma.

**What it actually automates (four layers, per the README):**

| Layer | Skills | What it does |
|---|---|---|
| Think | `bb-methodology`, `redteam-mindset` | 6-phase non-linear workflow, critical-thinking frame |
| Hunt webapps | 58 `hunt-*` | Per-class detection patterns, payloads, bypass tables, chain templates |
| Perimeter | 10 platform skills | M365/Entra, Okta, vCenter, SSL-VPN appliances (Cisco/Fortinet/Citrix/Palo Alto/Pulse/SonicWall/F5), SharePoint, cloud IAM, APK pipelines — "current 2024–2026 CVE chains" |
| Ship | `triage-validation`, `report-writing`, `evidence-hygiene` | 7-Question Gate, VRT-aware severity, OOS rebuttals, PII redaction |

**Classes it targets:** XSS, SQLi, SSRF, IDOR, LFI, SSTI, XXE, CSRF, CORS, open-redirect, auth/MFA bypass, OAuth, JWT,
race conditions, file upload, GraphQL, request smuggling, plus the enterprise platform families above.

**Install.**

```bash
# A: as a plugin (skills + 16 slash commands, namespaced, no copy into ~/.claude)
/plugin marketplace add elementalsouls/Claude-BugHunter
/plugin install claude-bughunter@elementalsouls

# B: copy install (also gives you the `hunt` scaffolder)
git clone https://github.com/elementalsouls/Claude-BugHunter.git && cd Claude-BugHunter
bash scripts/install.sh                  # macOS/Linux; also --all --burp-mcp for every harness

# cbh CLI only (works without a clone)
pipx install claude-bughunter
```

**Invocation.** Two interfaces, same content:

- **Conversational** inside Claude Code — describe the target in plain English and the matching skill auto-loads; or
  use the slash commands (`/hunt`, `/recon`, `/triage`, `/report`, `/validate`, `/chain`, `/autopilot`, `/scope`).
- **Deterministic CLI** (`cbh`) for CI, scheduled recon and reproducible lab checks:

```bash
cbh recon acme.com                     # crt.sh + subfinder, DNS resolve, HTTP probe -> recon/acme.com/
cbh surface acme.com                   # ranked P1/P2/Kill surface from manifest.json
cbh classify "https://api.acme.com/v1/users/42?next=https://evil.com"
cbh triage findings/idor.md            # 7-Question Gate -> PASS / DOWNGRADE / KILL
cbh report findings/idor.md --platform bugcrowd --out draft.md
cbh scope import h1:acme -o scope.md   # scope gate, fails closed
cbh recon acme.com --burp              # route everything through Burp 127.0.0.1:8080
```

`cbh recon` is genuinely deterministic and Burp-less: crt.sh + optional `subfinder`, stdlib DNS resolution (deliberately
not `dnsx`, to dodge the documented macOS arm64 segfault), 10-thread `urllib` probe capturing status / Server /
X-Powered-By / `<title>`, outputs `subdomains.txt`, `resolved.txt`, `live-hosts.json`, `RECON_SUMMARY.md`,
`manifest.json`. `cbh classify` is a 19-regex URL→skill matcher plus keyword fallback; `cbh triage` is keyword scoring
against the 7 questions; `cbh report` emits platform-shaped drafts and "never invents content" — every gap is a
`(fill in)`.

**Cost.** No licence fee. There is no price anywhere in the repo; the real cost is the harness — Claude Code
subscription or API credits — plus tokens per turn, and `cbh` alone is free (Python 3.9+, stdlib, optional
`subfinder`). Two runtime costs the README calls out itself: Anthropic's cyber safeguards block "vulnerability
exploitation or offensive security tooling development" by default (they point to the free, application-based Cyber
Verification Program to lift that for authorized work), and on Opus 5 a narrow set of higher-risk cyber requests
**silently fall back to Opus 4.8** rather than refusing — easy to miss in a long agentic run.

**When to reach for it.** You want (a) per-class chain templates that come from *paid* H1 disclosures rather than OWASP
abstractions, (b) a triage gate that kills a finding before you write 800 words, (c) a cheap deterministic recon pass
that drops a manifest other tools can read, (d) an engagement-folder skeleton (`hunt`) so findings/evidence/submissions
aren't scattered.

**Limits — stated by the project or visible in the code:**

- **External surface only.** Explicitly out of scope: internal AD (BloodHound, Kerberoasting, DCSync, AD CS), C2
  frameworks, post-exploit/lateral/persistence, AMSI/ETW evasion, iOS/hardware/RF/ICS, binary/kernel/browser internals.
- **Pattern recall, not target reasoning.** The `hunt-*` skills are distilled from 681 HackerOne reports: heavy on
  classes that H1 pays for, blind to anything a private program has never disclosed.
- **The skill layer does not execute.** Nothing in `skills/` sends a request; the model (or `cbh`) has to. Skills that
  describe a workflow can be followed incorrectly with no error.
- **`cbh triage` is keyword matching.** Absence of evidence counts as "not answered", so a well-written finding with a
  missing keyword gets KILLed, and filler keywords can push a weak finding to PASS. Treat it as a lint, not a judge.
- **The scope gate is per-host.** `cbh scope import` refuses path-limited assets and path-level exclusions and puts
  them in `review` — because host-level matching cannot enforce "do not test /blog". Do not read a passed scope gate as
  authorization for a path.
- **Freshness.** 2024–2026 CVE matrices and the disclosed-report corpus decay; a roadmap item ("refresh `hunt-*`
  skills with newer disclosed reports") is still open.

**Licensing / ethics.** MIT for code, CC BY 4.0 for methodology/wordlists — reuse is fine including commercially, with
credit to Sachin Sharma / Claude-BugHunter. The repo's own posture: assets you own or have **written** authorization
to assess, with `triage-validation` Q3 asking whether the asset is in scope. Do not reword an offensive engagement to
look defensive to get past a model classifier — the project says to enrol in CVP instead.

**Prompts/workflow worth adopting verbatim:**

- The **7-Question Gate** as a pre-write filter, with Q7 = "would a tired triager at 5pm Friday call this real?"
- **"Two requests are NOT enough"** for a race test — 30 concurrent streams, single-packet (this shows up in the OTP
  race procedure and is correct).
- **"Stay in ONE session"** during a prefix-oracle sweep, because re-auth regenerates the code.
- **"The CLI never invents content — the operator owns each placeholder."** The right default for any agent-drafted
  report.

---

## 2. HuntProxy — `BehiSecc/HuntProxy`

**What it is.** A Burp-replacement *workbench for AI agents*: a local daemon with a capture proxy, persistent Chromium
profiles, history search, replay, fuzzer, plugins and evidence store, exposed to the agent over **MCP over stdio**.
The author's framing is explicit — he wanted to stop "firing up Burp, making sure Burp MCP was alive, then asking
Claude for assistance", and to hunt from a VPS or a phone instead of a laptop. 403 stars, Apache-2.0, created 2026-07-27.

**What it does for a hunter — the workflow it enables:**

1. *Build context*: projects hold traffic, cookies, notes and findings together; the capture proxy records HTTP/HTTPS
   with a searchable history (`history_search` with `status>=400 method:POST`, `path:~"..."`, boolean expressions).
2. *Persistent named Chromium identities* — separate cookie jars per profile, so **cross-account testing is a
   first-class operation** ("store member.json as profile `member`, admin.json as `admin`, then compare"). This is the
   single most useful thing here for OTP/IDOR/BOLA work: the two-account dance the OTP catalogue needs, minus the
   private-window juggling.
3. *Map*: sitemap from saved traffic, JS file discovery, endpoint/param/email extraction, target-specific wordlists.
4. *Test*: Reply (reuse/modify captured requests over HTTP/1.1 or 2, or exact HTTP/1.1 bytes for framing tests), a
   Fuzzer with sniper/battering ram/pitchfork/cluster bomb, number ranges and regex-bypass payloads with response
   grouping, and request rules (ordered URL/header/body rewrites applied across proxy, browser, reply, fuzzer).
5. *Prove*: findings attach to the exact exchange; `copy_as` produces a runnable cURL **with** sensitive headers
   (`include_secrets: false` for redacted); diffs between saved exchanges.
6. *Human-in-the-loop*: `browser_cdp` hands the live browser to you for a login/CAPTCHA, then takes control back.

**Install.**

```bash
curl -fsSL https://raw.githubusercontent.com/BehiSecc/HuntProxy/master/install.sh | bash
HuntProxy doctor        # verify paths, browser deps, daemon
# Docker alternative: build, then run with --shm-size=1g, the supplied seccomp profile, /data volume
```

Linux (Debian 12/13, Ubuntu 22.04/24.04/26.04) and macOS 14+ on Intel/ARM64. Data lives in `~/.huntproxy` (override with
`--data-dir` / `HUNTPROXY_DATA_DIR`).

**Invocation.** Register the MCP bridge, then talk to it in plain English:

```toml
# ~/.codex/config.toml
[mcp_servers.huntproxy]
command = "/path/to/HuntProxy"
args = ["mcp"]
```

```json
{"mcpServers":{"huntproxy":{"command":"/path/to/HuntProxy","args":["mcp"]}}}
```

Example prompts the author ships (each maps to a tool the agent discovers itself): *"Browse the application, then show
me its sitemap, loaded JavaScript files, and state-changing requests."* / *"Replay exchange 42 with the id changed from
123 to 124, then compare the new response with the original."* / *"Fuzz the id parameter in exchange 42 with numbers 1
through 50. Group similar responses and show me the results that differ from the baseline."* / *"Use the Request
Smuggler plugin on exchange 42 … show me confirmed findings separately from diagnostic signals."*

CLI is for setup/diagnostics, not hunting: `init`, `serve`, `mcp`, `doctor`, `status`, `stop`, `restart`,
`project …`, `har …`, `backup`, `history clear`, `browser cdp`.

**When to reach for it.** You are driving an agent (not a human in Burp) and want the browser session, the traffic, the
replay, and the evidence in one addressable place; you need genuine multi-identity sessions; or you're hunting from a
headless VPS where Burp's UI is not an option. For OTP/2FA work: use it to hold the pre-MFA and post-MFA sessions side
by side and to diff the verify responses across two accounts.

**Limits — most of these the project says itself:**

- **Capture scope is not an outbound allowlist.** "Proxy, Browser, Reply, and Fuzzer can send requests that are not
  saved to History." Only the crawler and plugin host check scope. You supply the boundary.
- No hosted cloud backend; data is local — but it still talks to targets, to any upstream proxy you configure, and to
  AWS if `IpRotate` is enabled; your AI client/model provider processes what comes back over MCP.
- MCP tool results are capped at **24,000 bytes** with `output_truncated` notes — large bodies need narrowing, not
  `cat`. Two browser profiles per project by default. Idle daemon exits after 1h; project browsers stop after 30min.
- The **managed browser** is Chromium only; CAPTCHAs on datacenter IPs are expected, and the recommended fix is a
  residential proxy (see ethics below) or a manual CDP handoff.
- Plugins are "bounded" — they run under HuntProxy's network/credential/cancellation controls, so a plugin cannot do
  everything a script could.
- Accumulating local state (cookies, full exports, backups) makes `~/.huntproxy` a **secret store** — protect it;
  sanitized exports are for sharing, not recovery.

**Licensing / ethics.** Apache-2.0. The author's own security posture: non-root user and the supplied seccomp profile
for Chromium, loopback-only services, redaction of sensitive headers from routine inspection (explicit reveals are
audited), credentials preferred as temporary/test accounts. The residential-proxy recommendation is where an operator
has to be honest with themselves: proxying to defeat bot detection is acceptable for an in-scope target under a program
that allows it, and is exactly the kind of thing that gets a hunter banned when the program forbids evasion. Read the
policy before you rotate IPs.

---

## 3. `Frankcastleauditor/public-audits` — structure only

**What it is.** An audit portfolio: a single `README.md` index plus `reports/` (PDFs) — 39 private audits and the
Pashov/Shieldify/Cantina/C4 subsets, almost entirely **Rust: Solana (Anchor/pinocchio), Polkadot, CosmWasm**. Repo has
33 paths total; `README.md`, `reports/`, and one markdown finding file (`reports/sparkn-findings.md`). No
`METHODOLOGY.md`, no templates, no checklist — I checked the full file tree, so that is a structural fact, not an
omission on my part.

**Structure worth copying** (this is the only methodology it encodes):

- One table, one row per engagement: `ID | Protocol | Lang - ecosystem | Description | Provider | Findings | Report`.
  Findings are counted by severity (`1 High, 4 Mediums, 11 Lows`) — a density metric you can compare across auditors.
- A `Highlights` table for competitive results with rank **and** reward (`2nd place, $21,555.12 USDC`) — separates
  "audited" from "was paid for being right".
- An `NDA` marker instead of a dead link, and an `upcoming` marker for reports not yet released. Both are honest
  placeholders rather than broken references.
- A `## Other assets`-style separation (in the README: mobile apps, source, hardware) so out-of-model scope is still
  on the record.

**When to reach for it.** As a *target-selection* signal for Rust/Solana work: it tells you which protocols have been
audited, by whom, and at what severity density, before you spend a week on a program. The PDFs are the payload, and
another agent is extracting the findings — this document deliberately does not restate them.

**Limits.** No methodology, no severity rubric, no false-positive notes; NDA rows are opaque; descriptions are
one-liners ("Bonding curve", "Perpetual Market"), so you cannot learn the *mechanism* from the index alone.

**Licensing / ethics.** No licence file in the repo tree (so: all rights reserved by default — do not republish the
PDFs). Reading published audit reports of a program you intend to test is explicitly fine and is what the HackenProof
interviews recommend; re-reporting an already-disclosed finding as new is not.

---

## 4. `aibugbounty.beacon.host` — the 28-tool AI stack

**First, a correction to the brief's premise:** this is **not a bug bounty program**. There is no scope page, no
reward schedule, no submission portal and no rules-of-engagement document. It is a free, single-page training resource
("MAX", `@MAXdeg0`) that teaches a 28-tool, 5-level workflow, with progress saved in your browser via localStorage. The
"for AI agents" affordance is `llms.txt` — the whole page as one plain-text file you paste into a coding agent. Links
were "checked 24 November 2026".

**Structure (levels):** 1 map the surface (subfinder, assetfinder, amass, dnsx, httpx, naabu) → 2 collect URLs, params
and JS (katana, waybackurls, gau, waymore, ParamSpider, arjun, gf, LinkFinder) → 3 AI at your desk (Ollama, Burp AT,
BurpGPT, ReconAIzer, Nuclei `-ai`) → 4 hunt in scope (ffuf, Dalfox, gowitness, interactsh) → 5 agents & source review
(PentestGPT, hackingBuddyGPT, Strix, Shannon, Vulnhuntr). Each tool card carries: what it is, who it's for, the official
install line, an "in-scope try" command using `in-scope.example`, a heads-up on limits, and a tip.

**What it is actually good for.** The per-tool "limits" lines are unusually honest and are the reason to keep it:
subfinder is "passive only"; amass active modes "send traffic"; dnsx "resolves, it does not probe"; httpx "probes, it
does not find vulnerabilities"; naabu is "noisy and often restricted"; waybackurls results "may point at hosts that are
no longer in scope"; waymore response downloads are "slow and heavy … archived pages can contain secrets"; nuclei "only
finds what a template covers … treat every hit as unverified"; Shannon's own README says do not run it against
production; Vulnhuntr is Python-only and "a malicious codebase can try prompt injection".

**What it reveals about AI-target bug classes** (the genuinely transferable part):

- **Prompt injection arrives through the codebase, not the chat.** Vulnhuntr's warning that scanning an untrusted repo
  can be prompt-injected is the operational form of `ai.tool-trust`: the agent reading attacker-controlled text is the
  attack surface.
- **Model outputs are leads, not findings.** Stated three times (levels 3, 5 and the rules block): "treat every scanner
  or model hit as unverified until a human reproduces it", "the model is a typist, not the researcher", "if a step is
  missing from the notes, the draft must say so, not fill it in".
- **Data egress is a scope problem.** The level-3 checklist is about which data goes to a cloud model and which stays
  local; "never paste tokens, session cookies or customer data into a third-party chat".
- **Local-model triage of JS/recon output is the practical default** for anything containing someone else's data.
- The corresponding *payable* class — an external-facing LLM app that will happily run `SELECT * FROM
  customer_hierarchy` when asked — is documented independently on `bugbountytips.org`
  (`/tips/2X3SWJ31EVRG`), not here.

**When to reach for it.** As a checklist/ordering device for an AI-assisted recon run, and as the *limits* reference you
read before piping anything into a model. The `llms.txt` + paste-into-agent prompt is a good pattern for constraining
an agent ("ask for the allowlist first; refuse to scan hosts that are not on it").

**Limits.** It is a curated list, not tested tooling — commands are the projects' own documented one-liners, and
several tool claims are second-hand ("the project describes it as free"). No target-specific guidance, no severity
guidance, no per-program policy. Level 5 tools execute exploits; the page says lab/staging only, and that should be
treated as a hard rule.

**Licensing / ethics.** The page's rules block is the ethics section, and it is sound: written scope plus explicit
approval before any target, allowlist first and refuse non-allowlisted hosts, local models for sensitive data, rate
limits on every fuzzer/scanner, no Level-5 agents against production, no invented repro steps or severity in a draft.
Tool licences vary per project (PD/Apache/MIT for most; Burp AT is a paid Burp Suite Pro feature). Dalfox specifically
warns that fake download pages distribute malware — install from GitHub Releases or the official guide only.

---

## 5. `bugbountytips.org` — as a tool, not a tip list

**What it is.** A free, no-account aggregator: **395 tips, 754 writeups, 412 library entries**, sorted into 39
vulnerability classes, plus a "latest program changes" feed sourced from `arkadiyt/bounty-targets-data` (MIT). Each tip
page carries the class, the tags, the source writeup link and credit, and — the useful part — **structured** body text
with the actual request. Roughly half are "written with a model's help from <writeup>", which the page states openly.

**How to use it as a tool.** `/tips?vulnClass=<class>` per class; `/tips?page=N` for the chronological feed; each tip is
`/tips/<12-char-id>` (stable, citable). For this batch I harvested 193 tip pages across `authentication`,
`authorization`, `business-logic`, `race-condition`, `information-disclosure`, `subdomain-takeover` and the first eight
pages of the feed.

**Limits.** Model-summarised writeups can lose the precondition that made the original work — always open the linked
writeup before testing. No severity, no dedupe guarantee, no verification that a tip ever paid. Treat every tip as a
*hypothesis generator* with an unverified mechanism, which is exactly how the top researchers in the HackenProof piece
describe using AI output.

**Licensing / ethics.** Free to read. Program data is MIT (`bounty-targets-data`); the tips are third-party writeups —
attribute the original author, and do not republish someone's private report.

---

## Quick chooser

| Situation | Reach for |
|---|---|
| Need per-class chain templates / payload tables, fast | Claude-BugHunter `hunt-*` skills |
| Need a triage verdict before writing | `cbh triage` + the 7-Question Gate (below) |
| Need deterministic recon with artifacts other tools can read | `cbh recon` → `manifest.json` → `surface` |
| Agent must drive a browser, two identities, replay and evidence | HuntProxy |
| Two-account OTP/IDOR/BOLA comparison | HuntProxy named cookie profiles |
| Choosing which tool does which recon job, and what it can't do | aibugbounty levels 1–4 (limits column) |
| Deciding whether a Rust/Solana target is worth a week | public-audits index density |
| Looking for a concrete request to try on a class you know | bugbountytips.org by class |

## The one gate worth memorising (Claude-BugHunter, `triage-validation`)

All seven must be yes, or the *finding* dies, not just the write-up: (1) can I exploit this right now with a real
request, written out; (2) does it affect a real user who took no unusual action; (3) is the impact concrete — money, PII,
ATO, RCE; (4) is it in scope, host and endpoint; (5) did I check for duplicates; (6) is it on the always-rejected list;
(7) would a tired triager at 5pm Friday call it real. The workspace's own playbook (`webapp-bounty` skill) adds the same
list from the other direction and both agree on the punchline: a minute spent drafting something a triager rejects is a
minute not spent finding a payable bug.
