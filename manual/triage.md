# Triage discipline

The difference between a $50k report and a closed-as-informational report is rarely the bug.
It is whether the finding names an impact, a likelihood, and a reproduction that a triager can
run in under a minute. This file is the decision procedure for that, written for an agent that
has already found something and must now place it.

## 1. Severity = impact × likelihood, scored explicitly

Score both axes before naming a severity. Write the two numbers in the report — triagers
re-score, and a stated axis you got wrong is a discussion; an unstated one is a downgrade.

**Impact (what is lost, assuming the attack succeeds)**

| # | Impact | Anchor |
|---|---|---|
| 5 | Direct loss of user funds, unbounded; protocol insolvency | any user's principal leaves, or `badDebt > reserves + backstop` |
| 4 | Loss bounded to one market/pool; permanent freeze of user funds | one market's TVL, or funds unrecoverable without an upgrade |
| 3 | Unclaimed yield loss; temporary freeze; systematic value leak to a third party | yield, MEV extraction, a queue that unlocks later |
| 2 | Griefing/DoS with a workaround; gas griefing | liveness only, or attacker pays ≥ victim's loss |
| 1 | No value at risk; state handling, events, spec drift | QA |

**Likelihood (what it costs the attacker, assuming the code is as written)**

| # | Likelihood | Anchor |
|---|---|---|
| 5 | Unprivileged, single tx, no external conditions | any address, one call |
| 4 | Unprivileged, ≤ 3 txs, needs a flashloan or a chosen block | the standard attacker |
| 3 | Needs a market condition (thin liquidity, stale oracle, depeg, a liquidation window) | stateable and reachable |
| 2 | Needs a trusted role to act outside documented bounds, or a rare external event | admin misbehaviour, a pause, a fork |
| 1 | Needs the admin to be malicious, or a path with no executable steps | "the owner could, in theory" |

**Score bands → platform label**

| Score | Your severity | Immunefi | Code4rena |
|---|---|---|---|
| ≥ 20 | Critical | Critical | High |
| 12–19 | High | High | High, or Medium if a precondition is load-bearing |
| 6–11 | Medium | Medium | Medium |
| 3–5 | Low | Low | QA (Low) |
| 1–2 | Informational | — | QA / Gas |

Two calibration rules that resolve most arguments:
- **A score of 20+ with likelihood 2 is not critical.** "Admin can rug" is `5 × 1` or `5 × 2`,
  i.e. 5–10 — Medium at most, and normally acknowledged-not-paid.
- **Impact 5 with likelihood 5 is where duplicates live.** That is the class every auditor
  hunts, so the marginal value of a precise, runnable PoC is highest there.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization

## 2. The four questions that decide every severity call

1. **Whose money moves?** If it is the attacker's own, it is only a bug when the shortfall is
   socialised (bad debt, insurance fund, other LPs). Self-inflicted loss with no socialisation
   is a design note. Euler was critical because the donation created *pool* bad debt.
2. **Is the precondition part of the design or an accident?** "Liquidators may self-liquidate"
   in the docs → the finding must show the *bonus* exceeds what the protocol intends to pay,
   not that self-liquidation exists.
3. **Does a mitigation exist in the code?** A pause that works, a cap that binds, a guard that
   covers the path — check before writing "no mitigation". Reviewers lose more findings to
   existing mitigations than to bad analysis.
4. **Is the number bigger than gas and flash fees?** Put the arithmetic in the report:
   `profit = extracted - flashFee - gas - slippage`. If it is negative at mainnet conditions,
   it is Medium at best.

## 3. Duplicates: the two platforms behave differently, and that changes strategy

**Immunefi** — first valid submission wins, in practice. Reports are deduplicated by root
cause, severity is assessed by the Immunefi triage team against the program's impact list, and
most programs pay only the first reporter of a given vulnerability (a few have explicit
duplicate-sharing policies). Consequences:
- Speed matters more than polish. Submit a precise, minimal report fast, then extend it.
- Programs declare **primacy of impact** or **primacy of rules**. Under primacy of impact, a
  Critical-level impact on in-scope code can be paid even if the exact asset is not listed;
  under primacy of rules only the enumerated impacts count. Check which regime the program uses
  before you frame the impact.
- Disputes go to Immunefi mediation, which is why the *impact statement* (not the exploit
  detail) is what you are really writing.

**Code4rena** — duplicates are pooled. The judge groups findings by root cause and splits the
severity's award across all *satisfactory* duplicates. Consequences:
- Uniqueness beats speed. A duplicate of a well-known class is worth ~1/n of the pool;
  a distinct root cause with the same impact is a second full share.
- Splitting one bug into five submissions is penalised as "spam" by judges, not rewarded.
- The judge's severity decision is final; there is no appeal, only the sponsor's
  acknowledgement. So the finding must be self-evident *without* your prose — the code pointer
  and the PoC do the arguing.

**Both**: once a report is acknowledged and a fix is specified, a second report on the same
root cause is a duplicate even if the exploit path differs. New *impact* from the same root
cause is not.

Sources: https://docs.code4rena.com/awarding/judging-criteria ; https://immunefi.com/ (program pages state duplicate policy and primacy regime)

## 4. A PoC that survives triage

The triager's real question is: *can I run this and see the number, in one command, without
trusting the author?* Ten properties, in priority order:

1. **One command, deterministic.** `forge test --match-test test_exploit -vvv` or
   `anchor test --skip-build -t exploit`. No manual setup steps.
2. **A pinned fork.** `vm.createSelectFork(vm.envString("RPC"), 17_000_000);` — a block where
   the contracts are live. Never `block.number` (moving target), never a mock of the victim.
3. **Real assertions on real balances.** `assertGt(token.balanceOf(attacker), startBalance);`
   and a printed before/after table. "The transaction did not revert" is not a PoC.
4. **The delta in units, not percentages.** `+1_842_000e6 USDC`. Include gas and flash fee.
5. **Negative control.** Run the same test on the fixed/patched code and show it fails. If the
   protocol has no patch, add the one-line guard yourself in a `// patched` copy.
6. **The precondition list, explicit and minimal.** "Requires `pool.totalAssets() < 1e6`
   (true at block X, verifiable via `cast call`)". Anything unstated becomes the triager's
   "hand-wavy hypothetical".
7. **No privileged actor in the attack path.** If the PoC calls `onlyOwner`, say so in line 1 of
   the impact section — that is a trust-model finding, and the PoC must then show the *bound*
   being exceeded, not the capability.
8. **Runs in under ~60s.** No 10k-block fuzzing in the PoC (put fuzzing in a separate harness
   that produces a *specific* failing input, then hardcode that input).
9. **Self-contained.** One test file, the interfaces you need, no `console2` spam. Judges run
   dozens; a PoC that needs a private RPC or a local deploy script gets skipped.
10. **States what would NOT be a bug.** A final comment: "if `closeFactor` were capped at
   50%, `repay` would revert and this path closes" — it proves you checked the mitigation.

```solidity
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import {Test} from "forge-std/Test.sol";

interface IVault { function deposit(uint256, address) external returns (uint256);
                   function redeem(uint256, address, address) external returns (uint256);
                   function totalAssets() external view returns (uint256); }

contract Exploit is Test {
    IVault vault = IVault(0x...);          // deployed, unmodified target
    address attacker = address(0xA11CE);
    address victim   = address(0xB0B);

    function setUp() public { vm.createSelectFork(vm.envString("RPC"), 21_900_000); }

    function test_exploit() public {
        uint256 v = 10_000e6;
        deal(address(token), victim, v);

        vm.startPrank(attacker);
        vault.deposit(1, attacker);                     // 1 wei -> 1 share
        token.transfer(address(vault), v);              // donation D == V
        vm.stopPrank();

        vm.startPrank(victim);
        token.approve(address(vault), v);
        uint256 shares = vault.deposit(v, victim);
        vm.stopPrank();

        assertEq(shares, 0, "victim minted 0 shares");  // the finding, as an assertion
        uint256 out = vault.redeem(1, attacker, attacker);
        emit log_named_uint("attacker out", out);       // 2V - fees
        assertGt(out, 0);
    }
}
```

Triage-killers to avoid: a PoC that asserts a revert without showing the value that would have
moved; a PoC using a mock oracle; a PoC that depends on `block.timestamp` far in the future; a
PoC whose "profit" is a token the attacker cannot sell.

Sources: https://docs.code4rena.com/submit ; https://github.com/crytic/building-secure-contracts

## 5. The five rejections, and the exact counter for each

### "Admin can do X" (out of scope / acknowledged)
*Claim:* the path needs `onlyOwner`/`onlyRole`, so it is a centralisation note.
*Where it is correct:* the docs give that role this power, and users can exit before it is used
(timelock ≥ exit window, pause announced).
*Counter that works:* show the admin action **exceeds a documented bound** or **has no delay**.
Examples that were accepted as real: a fee setter with a documented 10% cap that accepts 100%;
a `_reduceReserves` that can withdraw reserves backing open positions (users cannot exit — the
rate is retroactively wrong); a pause that traps funds in a redemption queue during a run
(converts a price event into total loss).
*Counter that fails:* "the owner is an EOA, so it is unsafe." That is the trust model.

### "User error"
*Claim:* the victim signed/approved/omitted slippage, so the loss is theirs.
*Where it is correct:* the victim interacted with a third-party dapp, or set `minOut = 0` in a
direct contract call the protocol never prompted.
*Counter that works:* the protocol's own UI/library supplied the dangerous value (a router that
hardcodes `amountOutMin = 0`, a permit request for `type(uint256).max`, a "cancel" button that
does not reach the on-chain order). The canonical arc: **OpenSea's legacy-listing incident
(2022-01/02, ~$1.7M)** — initially framed as users failing to cancel old listings; the accepted
root cause was that cancellation on the new system never invalidated on-chain Wyvern orders, and
the platform reimbursed affected users. The lesson generalises: *if the protocol told the user a
risk was handled and it was not, it is not user error.*
*Counter that fails:* "users should read the code."

### "Known issue"
*Claim:* the sponsor documented this behaviour, or the class is public.
*Where it is correct:* the README/known-issues section names the exact behaviour **and** the
code implements a mitigation for it.
*Counter that works:* a **delta**. Known *class* ≠ known *instance*: "donation inflates the
exchange rate" is known; "the next depositor mints 0 shares and loses 100% of `V` because
`_decimalsOffset()` is 0 in `VaultV2.sol:41`" is not. Or: the mitigation exists in docs but not
in code, or covers one path (deposit) and not the sibling (mint).
*Counter that fails:* pointing at a public tweet about the same class.

### "Out of scope"
*Claim:* wrong asset, wrong contract, third-party dependency.
*Where it is correct:* the bug lives in a contract the program does not list and which the
protocol does not deploy (e.g., an upstream library bug with no protocol-specific misuse).
*Counter that works:* show the *protocol's* code is the thing that trusts the bad value —
the dependency is the source, the protocol's integration is the vulnerability. The best recent
illustration is the **read-only-reentrancy wave of 2023-06**: Curve's `get_virtual_price` was
third-party, but the *victims* were the protocols that consumed it as collateral without a
snapshot → those integrations were the findings and were paid. Likewise a **third-party oracle
with no freshness check** in the consuming lending market.
*Counter that fails:* "the dependency is buggy, therefore the protocol is at risk."

### "Theoretical"
*Claim:* no executable path; the impact needs conditions that do not occur.
*Where it is correct:* no PoC; the conditions require an actor who does not exist; the path
requires a price move the attacker cannot afford.
*Counter that works:* an executable PoC at a real block — this alone converts theory into
severity, which is exactly what happened with the **Vyper 0.2.15 `@nonreentrant` compiler bug
(2023-07)**: a "compiler-level, hard-to-hit" issue became ~$70M of losses in days once someone
showed the executable sequence. Second-best: cite the protocol's *own* parameter values that
make the condition inevitable ("liquidation bonus 8% > typical oracle update delay of 30s ⇒
every liquidation is front-runnable").
*Counter that fails:* a long argument that the condition "could" happen.

### Two more rejections worth pre-empting
- **"Self-report / no funds at risk"** — for bugs that only affect the attacker's own position.
  Pre-empt by showing the socialisation path (bad debt, insurance, LP share price).
- **"Already exploited / public"** — irrelevant to validity. **Wormhole** was exploited in
  2022-02 for ~$326M and Immunefi still paid its then-largest bounty ($10M) for the report;
  severity follows impact, not novelty. The reverse also holds: a public post-mortem of a
  *different* protocol's identical bug does not make your instance a known issue.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria ; https://rekt.news/

## 6. The dispute playbook (when you disagree with the triage outcome)

Write once, in this order, and nothing else:
1. **Restate the impact in one sentence** with the number. Not the mechanism.
2. **Point at the line.** `File.sol:412`. One line, not a section.
3. **Show the mitigation the triager believes exists is not on the path.** This is the single
   most persuasive move — it is a factual claim about code, not a rhetorical one.
4. **Give the failed negative control**: "run `test_fixed` — it still passes, so the guard you
   cite does not cover this entry point."
5. **Offer the reduced claim** if the disagreement is about magnitude: "if you hold that the
   admin is trusted, the same root cause still yields `Medium` because the non-admin path
   through `mint()` reaches it." Downgrading yourself once is credibility; twice is capitulation.

Never argue from class ("this is a textbook reentrancy"). Class arguments invite "then it is
known". Argue from **this line, this block, this number.**

## 7. Pre-submission checklist

- [ ] Impact scored 1–5 and likelihood scored 1–5, both written down.
- [ ] The loser named: users / LPs / reserve / insurance fund / protocol.
- [ ] PoC runs in one command, on a pinned fork, with before/after numbers.
- [ ] Negative control on the fixed code fails to reproduce.
- [ ] Preconditions listed, each verified with a `cast call` at the same block.
- [ ] Profit arithmetic includes flash fee, gas, and slippage.
- [ ] Every mitigation in the code checked, and the ones that do not apply listed.
- [ ] The five standard rejections pre-empted in one line each.
- [ ] Root cause points at a state variable, a check, or an arithmetic expression — not "improper
      validation".
- [ ] One submission per root cause, not per symptom.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization ; https://github.com/transmissions11/solcurity
