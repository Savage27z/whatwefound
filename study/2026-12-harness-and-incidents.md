# Study pass: how OpenHack works, and how five December hacks actually happened

Two halves. First the harness — what it does mechanically, and which of its habits we should adopt
because they cost us real findings this month. Then the incidents — mechanism-level, with the invariant
each one broke, so the next audit can ask the same question of a different codebase.

---

# Part A — OpenHack (github.com/openhackai/OpenHack), read at the source

A local harness: TypeScript app, a Python engine under `src/harnesses/pentest/engine/src/ph4/`, and a
Docker sandbox that can only reach hosts declared in scope. Two modes: source scan, and pentest of a
running app. The pentest engine is the interesting one and it is built out of twenty small modules with a
consistent philosophy: **code owns the state, models only contribute to it**.

| Module | What it does | Why it exists (their own measurements) |
| --- | --- | --- |
| `recon.py` | Maps the app before any model turn: follow links, read every script, robots/sitemaps/API descriptions, wordlists under each directory found, then read what that turned up. Writes a route inventory the tester starts from. | A model guessing paths missed six routes that an unlinked page's own script named — it tried `/api/admin`, never `/api/internal`. |
| `graph.py` | One shared graph of `goal/asset/intent/fact/finding/suspect` nodes, journaled append-only. Only the planner (or code) creates intents; workers only add facts. | Several agents on one target otherwise corrupt shared state. |
| `swarm.py` | Code writes coarse intents (one per weakness family × application, plus one per route batch). Workers lease one, test it in a fresh context, report, close. They share notes and findings through files. | A single agent spent half a 52-minute run waiting on wordlists, serialised commands it had issued together, and blew a context to 370k tokens per turn while never trying whole classes of attack. |
| `coverage.py` | A ledger: per route, which attack classes were tried, and as whom (`anonymous/user/second_user/privileged`), derived from the commands actually run, not the agent's opinion. The least-tested combinations go into the next prompt. | The tester reached 4 of 5 routes holding a known vulnerability, and on most misses it had never sent that class of attack at all. |
| `review.py` | A tool-less reviewer sees the whole finding list, returns merge groups and drops only — never rewrites. | Testers produce the same bug several times; merging *different* bugs is what lost the most benchmark credit, so merges are conservative. |
| `validate.py` | A separate agent, with no sight of the tester's work, replays the finding from fresh requests and answers `confirmed / not_reproduced / inconclusive`, requiring **a control request that shows the secure behaviour differs**. | A "confirmed" that came from the report's own evidence was a false positive generator. |
| `poc.py` | A fresh agent writes one self-contained script; the *harness*, not a model, runs it twice — plainly (must print `POC-CONFIRMED`, exit 0) and with `control` (must fail). Both must behave. | A script that prints its marker unconditionally fails the control run, so the marker means something. |
| `severity.py` | One rubric for every model, plus code-enforced **minimums** per class that can only raise a rating. | Validators rated unauthenticated account takeover and "delete any user" as *high*. |
| `guardrails.py` | Refuses commands carrying destructive payloads (drop/truncate/alter, stopping the DB or host, wiping app files) on non-destructive engagements. Errs toward running. | Rules of engagement that only exist in a prompt are not a control. |
| `engagement.py` | A run against a real system does not start without a scope file naming what may be tested and on whose authority. | Traceability of authorisation per result. |

**The five habits worth stealing, in the order they would have saved us money this month:**

1. **Mechanical recon before judgement.** Our GOKA work started from a bundle we happened to read; theirs
   would have enumerated every action name by following the app, and would not have stopped at the ones
   the landing page calls.
2. **Coverage as a ledger of (route × class × identity).** We tested Ticko broadly but not systematically:
   no lane ever stated "here are the 92 routes and the 16 classes, and here is the empty matrix". That
   matrix is what turns "we found nothing" into "we tested everything".
3. **An independent validator with a control.** The Ticko funding claim survived my own belief and died
   under a control. Their pipeline would have killed it at `validate` before it ever reached me.
4. **PoC + control run by code, not by the model.** "I saw the server do it" becomes a script that must
   also fail against the legitimate path. This is the difference between evidence and recollection.
5. **Minimal, code-enforced severity floors.** I rated a live account-takeover-adjacent defect "Medium"
   because the escalation step was unproven; a floor per class prevents that talk-down.

---

# Part B — The five incidents, at mechanism level

## B1. Panoptic V2 — two fee counters that could disagree, and an unchecked subtraction

**Mechanism.** Option sellers put liquidity in a Uniswap V3 range and are owed premium from the fees that
range collects. Panoptic tracks the fee counter in two forms: a **stored** counter that moves only when
Uniswap actually pays out, and an **estimated** one that adds fees Panoptic computes as pending. Settling
premium while keeping the position open saves the *estimate* as the position's snapshot. Uniswap credits a
position only when something touches it, rounding each credit **down to whole wei**, and every user of the
position manager on the same ticks shares one Uniswap position that anyone can touch by minting a dust
position.

So the attacker pushed the estimate ahead of reality and saved it as a snapshot:

1. Sell an option into an **empty range** (nobody else in those ticks, so they own every number).
2. Swap 0.65 WETH in and out to seed real fees.
3. Thirty times: swap 80,000 wei and mint a dust position on the same ticks. Each swap leaves 30 wei for
   LPs, the shared position holds ~1.9% of active liquidity, so each touch owes ~0.6 wei — **rounded to
   zero, thirty times**. The stored counter therefore moved by 1 wei.
4. Panoptic's estimate does the same arithmetic over the whole stretch at once and gets ~16.9 wei; settle
   and keep open → that becomes the snapshot.
5. Sell a third option, which touches the range for real: the stored counter moves 1 wei and lands
   **10,769 units below the snapshot**.

**The break.** Inside an `unchecked` block, `_getPremia` computes `(counter − snapshot) × liquidity / 2^64`.
Counter is below snapshot, so the subtraction wraps; after a cast to `int128` the premium is **−7 wei**.
`_calculateAccumulatedPremia` then rewraps a signed value as unsigned: −7 becomes `2^128 − 7`.
`_getAvailablePremium` scales it by `settled / accumulated` and caps it at "amount owed" — which is already
the broken number, so the cap is inert. Result: **1,836,749,488,765,707,537,954,809,279 wei ≈ 1.84 billion
WETH**, and the RiskEngine adds it to the account balance as returned collateral because the caller asked
for unpaid premium to be counted. The solvency check then passes on a number that cannot exist.

**Invariant broken.** "A position's premium is non-negative and bounded by the fees its range actually
received." Their fix direction: never let an estimate be saved as the settlement snapshot, bound premium by
realised fees, and remove the signed→unsigned rewrap that turns −7 into 2^128−7.

**Detector for the next audit.** Any accumulator pair (`stored` vs `estimated`) where the estimate can be
persisted; `unchecked` blocks containing a subtraction whose result feeds a signed symbol; casts from
`int128`/`int256` to `uint128`/`uint256` on a computed payout; "cap at amount owed" where the cap's own
value is the untrusted one; collateral valuation that accepts *unpaid* value.

## B2. The same protocol family — collateral valued from a pool the attacker trades in

An alert-bot account describes a flash loan of 207.5k USDC + 101.5 WETH, **33 chunked swaps** against the
thin WETH/USDC 0.3% pool to walk its tick, then tokenized options minted while the pool was skewed, and the
collateral vault's `dispatch`/`withdraw` called repeatedly — ~127 WETH and ~350k USDC out, ~209k net.

**Honest note for the record:** this narrative and B1 describe overlapping numbers for the same day and the
same pool family, and I cannot reconcile them from outside — B1's trace-level account (counter drift, wrap)
explains the same 209,250 USDC on the same market. Treat them as **one incident with two competing
explanations** unless a trace says otherwise; the verifiable one is B1, because every step cites a
`positions()` read. The lesson survives either way: **a risk engine that prices collateral from a pool the
caller can trade is a bug on its own**, independent of which of the two mechanisms drained the pool.

**Invariant.** "Collateral value is derived from a price the account holder cannot move inside one block."

## B3. EVAA on TON — the denominator, not the oracle

100 tsTON (≈$90) became a $1.2M credit line. The loop: **borrow ~9,748 tsTON from a sub-account and repay it
immediately, hundreds of times**. Each round nets the sub-account to zero, but the pool's *recorded* tsTON
deposits fell — 4.66M → 237K → 0.01 — while 3.84M real tsTON still sat in the pool's wallet. Interest is
shared over recorded deposits, so with the denominator near zero the tsTON supply rate ran 0.80 → 1,837 →
29,195 → 46,000+, and balances derived from those shares made 100 tsTON look worth millions. Borrowed
796,299 USDT, 494,071 GRAM, 28,736 tsUSDe, 3,080 stGRAM; out through six fresh wallets and two bridges.

**Invariant broken.** "Recorded total supply never falls without a matching token transfer out." This is the
share-accounting class: the number that divides interest is also the number that values collateral, and
anything that moves it without moving tokens is an inflation primitive.

**Detector.** For every share/rate model: is the denominator the real on-chain balance or a counter? Can a
borrow/repay (or supply/withdraw) pair change recorded supply with no transfer? Is the same rate used for
interest *and* collateral? Is there a per-block rate change bound?

## B4. Drift v1 — a retired programme that still paid

Shut down in May 2022, never deactivated, upgrade authority gone so nothing could be patched. The refund
claim paid the user's share and **never cleared the claimed balance**, so the same $10 claim stayed valid;
a fresh account repeated it ~54,000 times (~$540k) out of the unclaimed pool. No key was stolen — the
victims are users who never collected.

**Invariant.** "A refund balance is unclaimable after it has been paid once." Two supporting failures: no
per-account cap, and no kill switch on a retired programme.

**Detector.** Claim instructions that transfer without setting a `claimed` flag or zeroing the balance;
retired-but-callable programmes holding a balance; accounting that keys dedupe on the account rather than on
the obligation.

## B5. Coldcard — 256 bits that were really 40

A firmware bug in the PRNG (Yasmarang) collapsed wallet entropy from 256 bits to **~40 bits**, and the
recoverable inputs are enumerable: RTC range, SSR, chip UID blocks, keypad buffers, mixer skips. Public
tooling reproduced the PRNG bit-exactly, collected 8,450+ victim addresses, confirmed 340 wallet matches by
scanning 47M scripts offline, and swept 1,816 BTC across 5,200+ addresses in four waves. A firmware update
**does not repair a seed already generated** — the only remedy is migrating to a new seed behind a
passphrase.

**Invariant.** "Seed entropy equals the advertised bit strength, and the PRNG's inputs are not recoverable
from the device." Note the second half: an RNG can be cryptographically fine and still be predictable if its
seeding inputs are device-observable.

**Detector.** RNG health self-tests before key generation; seed sources that mix in device-readable values
with small ranges; documentation that tells users a firmware upgrade protects existing seeds.

---

# Part C — What this changes in how we hunt

| When auditing… | Ask the Panoptic question | Ask the EVAA question | Ask the Drift question | Ask the Coldcard question |
| --- | --- | --- | --- | --- |
| perp DEX / options (Ticko et al.) | Is there an accumulator pair where an *estimate* can be persisted, and an unchecked subtraction feeding a signed→unsigned cast? | If a share price drives both funding and collateral, can a borrow/repay loop move the denominator? | Can the same settlement be replayed after it has been paid? | — |
| casino / betting (GOKA, ShaftKings) | Is any bonus/premium ledger priced from a value the player can touch? | Is a wagering requirement or reward rate divided by a counter the player can influence? | Can a claim be re-submitted with the balance left intact? | Are promo codes or session ids drawn from a small space? |
| wallets / custody | Is any fee or premium path checked with `unchecked` math? | Is the collateral valuation rate the same one interest uses? | Is a refund or sweep callable twice? | Is seed entropy seeded from device-observable inputs? |

The habit to carry is not "look for underflows". It is: **for every number that can be negative, find what
bounds it; for every number that divides, find who can change it; for every claim that pays once, prove the
balance is cleared.**
