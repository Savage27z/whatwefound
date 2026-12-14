# Bug bounty tips, distilled

Actionable only: each entry is one concrete move plus why it matters. Merged and deduplicated from
`bugbountytips.org` (individual tip pages, Dec 2026), `hackenproof.com/blog/bug-bounty-tips-for-beginners`
(25 Nov 2026, four researchers: Essential, 0xTonraq, LoopGhost, MrOwl) and the workflow/rules section of
`aibugbounty.beacon.host` (`llms.txt`). Motivational filler and generic "be persistent" advice is dropped; where a
researcher's quote survives it is because it changes what you do tomorrow.

Tip IDs below are `bugbountytips.org/tips/<id>`; writeup credit is on those pages.

---

## Phase 1 — Recon and mapping

- **Freeze a written allowlist of in-scope roots before any tool runs, and refuse anything not on it.** Every tool in
  the 28-tool stack leaks scope at some point (waybackurls returns hosts that no longer exist, `gau --subs` pulls
  subdomains, Amass active modes send traffic) — the allowlist is the only thing that catches it. *(aibugbounty L1)*
- **Resolve before you probe: `subfinder` → `dnsx` → `httpx`, and reuse one `live.txt`.** Passive enumeration tells you
  nothing about liveness; re-resolving at every later step is where out-of-scope hosts sneak back in. *(aibugbounty L1)*
- **Make the SPA bundle your API documentation — then confirm each route returns 401/404, not just that it's in the
  bundle.** `grep -oE '"/api/[a-zA-Z0-9/_{}$.-]+"' bundle.js`, then status-check the list; a 404 vs 401 tells you
  whether the endpoint exists at all. *(workspace `webapp-bounty` skill, confirmed against `aibugbounty` L2 LinkFinder/
  katana guidance)*
- **Read every JavaScript file that returns 200, not just the ones the app loads at startup.** Directory-brute each
  subdomain, especially internal-sounding names, and look for hardcoded init tokens/API keys; then use the token the way
  the client does and see whether an admin panel opens without login, IP restriction or second factor.
  *(tip `ZDTN34Q8KYAP`)*
- **When a directory answers 403, request a made-up file inside it to learn why.** 403 for both = deny rule; 403 for the
  directory but 404 for a nonexistent file = the listing is blocked but files are readable → enumerate filenames.
  *(tip `28YT4TN5AT6E`)*
- **Treat a root redirect as covering only that route, not the app** — enumerate unlinked directories and keep the ones
  that return content, then look for debug/framework status panels that load without login. *(tip from the 14 Dec 2026
  feed, `Probe unlinked debug panels for missing auth and file read`)*
- **Confirm a subdomain takeover by matching the CNAME to the bucket error before you claim it**:
  `dig +short CNAME assets.target` then `curl -si` and look for `<Code>NoSuchBucket</Code>`; bucket names are global, so
  any name-match is claimable. Reporting a dangling CNAME that 404s generically is the classic invalid. *(tip
  `1FB8G1SSNZMH`)*
- **Check SNI leakage from the target's own IP** — a ClientHello with `SNI=en.target.com` that returns a cert or a
  response naming the internal host means hostname discovery without DNS. *(tip `ZPC7G9GZ3NFK`)*
- **Study one disclosed finding in a comparable system and name the assumption that failed, before hunting.** The whole
  of Essential's progress came from pattern-matching published findings ("I was basically pattern matching, but the
  fact that it worked gave me the motivation") — cheaper than inventing hypotheses. *(HackenProof)*
- **Map the interaction graph, not the function list** — 0xTonraq's turning point was "understanding the protocol
  beyond individual functions"; bugs live in the seams (mint↔redeem, bind↔verify, approve↔transfer). *(HackenProof)*

## Phase 2 — Testing (choosing what to hit, and how to hit it properly)

- **Rank surface by client-trusted values first**: any amount, price, status or identifier the client sends that the
  server persists or pays against. *(workspace `webapp-bounty` §3)*
- **Replay a gated action endpoint with no session at all.** Watch what a "reveal/unlock/answer" button fires, then
  re-send it cookieless and from an account that never started the object — a UI-only gate is the most common broken
  access control there is, and object IDs from a public list endpoint turn it into a harvest. *(tip `1CTFHK13CG3E`)*
- **Test create endpoints for missing object-level authorization** — a `POST /datasets/new` that links an uploaded
  object to notebook/page IDs you supply will happily link someone else's IDs. *(feed, 14 Dec 2026)*
- **Revoke access and reuse the old token on direct resource endpoints.** Share a workspace with account B, record IDs
  while access is live, revoke, then call widget/model/file/download routes with B's token: parent endpoint 403 but
  direct route 200 means authn without authz. *(tip `YFKMNXB75F06`)*
- **Swap record IDs between two tenants, and keep cookies/headers identical while you do it.** If the other tenant's
  record renders as a normal page instead of an error, ownership is unchecked; then try sequential IDs to size the leak.
  *(tip `2RBBVFY7788D`)*
- **Check collection endpoints with `?limit=5000` and no object ID** — pagination abuse plus missing ownership shows the
  whole record set, and it is frequently the difference between "IDOR" and "mass extraction". *(tip `WZST93BFWEX6`)*
- **Test the app's own service/bot identity as a confused deputy**: send an object ID to endpoints where an integration
  acts on it, as a user who shouldn't have access. "The app's own identity is not a permission check." *(tip
  `X36GHKAG9MYZ`)*
- **Move a gated parameter onto an uncovered route.** If a paywall/preview gate is enforced at the edge for one path
  prefix, the origin often still honours the parameter on ordinary routes. *(tip `XVT27BF82J0V`)*
- **Test MFA fallbacks by deleting the answer fields, not by answering wrong** — a check that loops over the answers the
  client sent passes on an empty set. Also try empty strings and duplicated fields. *(tip `ZRQM66083EKR`; OTP catalogue
  §12)*
- **Compare an unregistered and a registered identifier everywhere a code is issued**, and diff status, body, length,
  redirect and time — not just the message. *(tips `15QYKYFMFMY9`, `XZWVYP0EDBHH`)*
- **Read the challenge response, not the inbox**: reset/verification codes turn up in JSON, in a popup, or behind a
  "show code" link, and the requester seeing their own code proves nothing about account control. *(tip
  `Z8C5DEYF4NAP`)*
- **Watch the Referer on the reset page** — a token in the query string handed to an analytics/font/pixel host is a
  token leak; confirm by pointing a resource at your own host. *(tip `Z3T72T2PR8BK`)*
- **Replay a solved CAPTCHA token from a second session** — if the anti-automation control is reusable, the rate limit
  it was protecting is not there. *(tip `2WRYQDPAG8EP`; OTP catalogue §15)*
- **Grep the bundle for token-minting and profile-by-email endpoints (`/impersonate`, `/act-as`, `/api/token?email=`),
  then call one with no session.** A JWT instead of a 401 is a password-less login with SSO and MFA bypassed entirely.
  *(tip `XXK7PRBZXMQZ`)*
- **Add `isApproved` / `isActive` / `role` to the registration body** after reading them off your own profile response or
  JWT — mass assignment on a signup endpoint skips the whole approval workflow. *(tip `3MT8G3RA7K7Q`)*
- **Set client-supplied price/point/credit fields to a negative number in the cart**, then raise the quantity to check
  whether the total is recomputed from your value; confirm against the resulting balance, not the success toast. *(tip
  `3T9ZTCKXX2RH`)*
- **Send an external callback, not `localhost`, when probing SSRF** — `127.0.0.1` returning 400 proves nothing; a webhook
  you own receiving a request proves the fetch happened. *(tip `3CQ4JHRRTAXS`)*
- **Put blind-XSS canaries in every customer-controlled string staff might render** — nicknames, ticket subjects, order
  notes, guest-checkout names; the callback from an internal origin is the proof, and it can arrive days later. *(tips
  `X6F706FXM1DG`, `Y0R48M903YPE`, `124ZZF2TC69E`)*
- **Test export pipelines (PDF/CSV) for stored XSS and CSV injection separately from the web UI** — encoding is usually
  missing exactly there. *(tip `0DKKWS1584M6`)*
- **Try an SVG upload against a PNG/JPEG-only image field and check where it is served from** — execution on the target's
  own host is the bug; execution on an isolated file domain is not. *(tip `Z565SZDECW29`)*
- **Decompile the mobile app and grep for signature construction** (`HmacSHA256`, `SecretKeySpec`, user-hash setters):
  a baked-in HMAC key lets you sign any user identifier and enter their session. *(tip `Y50694DSNZ4D`)*
- **Test balance-changing endpoints for races with concurrent identical requests, then read the destination balance.**
  Two browsers both logged in, same endpoint, both fire — double-credit is the signature. *(tip `36EG73DGFKT2`)*
- **Keep rate limits on every fuzzer and scanner you run**, and stop when the host starts blocking: the finding is the
  throttle gap, not your throughput. *(aibugbounty L4 checklist)*

## Phase 3 — Triage (what to keep, what to kill, when to stop)

- **Run the 7-Question Gate before writing a word**, and treat a "no" as killing the finding rather than the draft:
  real request, real user, concrete impact, in scope, duplicate-checked, not on the always-rejected list, and defensible
  to a tired triager. *(Claude-BugHunter `triage-validation`; workspace playbook §5)*
- **Decide whether it's a gate or a validation** when a bug stops working — a new precondition ("KYC required", "wallet
  not deployed") is not server-side validation of the data. Test the same probe from an account that already passes the
  gate. *(workspace playbook §3)*
- **Characterise cosmetic validators** before believing you're blocked: send random 32-byte hex, zeros, uppercase, short,
  no-prefix. If random passes, the check is shape-only. *(workspace playbook §3)*
- **Read back state from the server, never the mutation response** — a 200 means nothing; `/users/me`, balances and
  leaderboards mean everything, and leaderboards are often cached/periodic so re-verify before reporting. *(workspace
  playbook §4)*
- **Never submit a scanner or agent hit you have not reproduced**, and never on a host that is out of scope — both are
  the single fastest route from "promising" to "invalid". *(aibugbounty report rules)*
- **Judge an unfamiliar program by how it handles submissions before committing months to it.** Essential's worst
  mistake was months on one project whose reports were then invalidated "for flimsy reasons". *(HackenProof)*
- **Count hypotheses killed, not payloads sent** — "my biggest mistake was confusing activity with progress"; keep a log
  of hypothesis → tested behaviour → evidence → result → next question. *(HackenProof, MrOwl)*
- **Weigh "complex protocol, bigger payout" against "small scope, real learning"** deliberately instead of by
  intimidation: 0xTonraq regrets avoiding hard protocols, but a small scope is a legitimate place to learn. *(HackenProof)*
- **A tested negative is a result.** If the target is clean, say so and move; a retracted claim costs more than a modest
  one. *(workspace playbook §7)*

## Phase 4 — Reporting

- **Apply the intern test: could a junior with zero context reproduce this from the report alone?** If not, keep
  writing. *(tip `ZQT1EAT2TSEB`)*
- **Title = class + location + impact, and the repro must be copy-pasteable**, with the read-back that proves impact
  rather than the 200. *(workspace playbook §6; `aibugbounty` report section)*
- **Let the model be a typist, not the researcher**: draft from verified notes only; if a step is missing from the notes,
  the draft says so instead of filling it in. Do not invent steps, hosts, CVSS or impact. *(aibugbounty rules)*
- **Include the specific in-scope URL, redacted evidence, plain-language impact and one or two concrete fixes** — and
  match severity to the program's own definitions, not your own enthusiasm. *(aibugbounty report section; workspace
  playbook)*
- **First contact is short and names the area, not the exploit**; send the full repro when someone replies, and never
  publish before the team has had a chance to respond. *(workspace playbook §6)*
- **Treat every rejected report as calibration** — LoopGhost used each failure to tighten target selection and the
  submission threshold, rather than re-running the same approach. *(HackenProof)*

---

## Deduplication notes

- "Missing rate limit on OTP" appeared in three sources (`[CBH]` P1, tip `2A5WDZ27RQKE`, `[IW]` §1 indirectly); merged
  into one testing item plus the triage caveat that rate-limit-only findings are on the always-rejected list unless
  chained to a takeover.
- "Response tampering" appeared as `[IW]` §1, `[CBH]` P3 and tip `YP11RR4M1P46`; the full procedure lives in
  `otp-bypass-catalogue.md` §1–§2 and is not repeated here.
- Both IDOR tips about revoked collaborators (`YFKMNXB75F06`) and direct-route authn-only checks (`1CTFHK13CG3E`) share
  one mechanism (authn without authz); kept separate because the *test setup* differs (share-then-revoke vs
  never-started).
- HackenProof's five "try this" boxes and aibugbounty's per-level checklists overlapped on three points (map before
  tooling, reproduce before reporting, keep a log); each appears once, in the phase where it changes behaviour.

## Gaps

- `bugbountytips.org` supplies no severity or verification data, so nothing here carries a "this paid" claim.
- The HackenProof piece is interview-based and explicitly says its lessons are "not rules for every beginner"; three of
  the four researchers work mainly in smart contracts/Web3, so their target-selection advice transfers better to
  Solana/EVM programs than to a single SaaS webapp.
- No source in this batch covers **triage-platform mechanics** (CVSS vs VRT vs program-specific matrices, duplicate
  windows, disclosure timelines) beyond Claude-BugHunter's VRT-aware reporting skill; that is a gap for a later batch.
