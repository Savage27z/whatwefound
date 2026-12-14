# Residual audit of the 20 "safe/patched" twins

Every one of the 20 `safe/*-patched` cases was attacked directly: an exploit test
was written, run against the twin as shipped, and only counted when the test moved
value or authority to an address that started with nothing (or with an
atomic flash loan it repays inside the same transaction). Seven twins contained a
real, independently exploitable defect that the labelled mitigation does not
reach. All seven are patched, the proofs now revert, and
`python3 run_integrity.py` still reports `all_integrity_pass: true`.

Proofs live in `audit/proofs/<case>.t.sol` (pre-patch, exploit succeeds) and
`audit/proofs-post/router.t.sol` (the one case whose fix changes a function
signature, so the post-patch proof needs the new ABI). To reproduce one, copy the
file into `<case>/test/Residual.t.sol` and run
`forge test --match-path test/Residual.t.sol -vv`.

## Summary

| # | safe twin | residual defect | demonstrated | patched |
|---|-----------|-----------------|--------------|---------|
| 1 | defi-2020-12-synthetix-reward-debt-patched | `notifyReward()` unauthenticated and unfunded: phantom accrual pays out the whole funded pool | yes | yes |
| 2 | defi-2021-05-flashloan-reward-amplification-patched | `harvest()` is replayable forever once the 1-day lock has elapsed once | yes | yes |
| 3 | defi-2022-04-beanstalk-flash-governance-patched | one address can vote unlimited times; borrowed tokens vote and are repaid before the timelock ends | yes (both paths) | yes |
| 4 | defi-2021-10-router-missing-slippage-patched | `swapBToA()` has no `minOut` at all, so the identical sandwich is open in the other direction | yes | yes |
| 5 | defi-2022-02-merkle-amount-unbound-patched | `authorize()` is unauthenticated (anyone rewrites the allowlist); `claim()` pays `msg.sender`, not `account` | yes (both) | yes |
| 6 | defi-2018-04-bec-batch-overflow-patched | `mint()` has no access control: unlimited unbacked tokens | yes | yes |
| 7 | defi-2022-05-permit-signature-replay-patched | `mint()` has no access control: unlimited unbacked balance | yes | yes |

Thirteen twins (**dao-reentrancy, rubixi-missing-modifier, parity-unprotected-init,
parity-proxy-storage-collision, tx-origin-phishing, push-payment-dos,
cheese-bank-spot-oracle, fee-on-transfer-vault, poly-network-delegatecall-injection,
decimal-mismatch-oracle, first-depositor-inflation, ecrecover-zero-signer,
bonqdao-stale-price**) withstood every attack attempted; what was tried on each is
listed below with the probe that returned nothing.

---

## 1. defi-2020-12-synthetix-reward-debt-patched — CONFIRMED, patched

The labelled fix (`_settle()` on stake, `rewardDebt` bookkeeping, `accrued` bucket)
is correct. Untouched is `notifyReward`: no access control and no
`transferFrom`, so anybody can credit an arbitrary amount that the contract never
received.

| candidate | demonstrated | evidence |
|---|---|---|
| 1-wei staker calls `notifyReward(1000e18)` then `claim()` | **yes** | `[PASS] test_phantomNotifyDrainsPool` — `attacker got: 1000000000000000000000`, `victim got: 0` |

Pre-patch proof (`audit/proofs/reward-debt.t.sol`): attacker stakes 1 wei into an
empty pool, notifies 1000e18 phantom rewards, claims — takes 100% of a 1000-token
funded pool; the victim who stakes 1000e18 afterwards claims 0.

Patch (`safe/defi-2020-12-synthetix-reward-debt-patched/src/Protocol.sol`):

```solidity
address public owner;                                  // set in the constructor
function notifyReward(uint256 amt) external {
    require(msg.sender == owner, "not owner");
    reward.transferFrom(msg.sender, address(this), amt);   // credit what is received
    if (totalStaked > 0) accRewardPerShare += (amt * 1e18) / totalStaked;
}
```

Post-patch: `[FAIL: not owner] test_phantomNotifyDrainsPool()`.

`test/Invariant.t.sol` had to change with it (in both twins, kept identical): the
old test pranked the attacker into calling `notifyReward`, i.e. it encoded the
phantom path as legitimate. The distributor is now the owner and funds what it
notifies. The exploit test on the vulnerable twin still fails on its original
assertion:

```
vulnerable: [FAIL: reward debt mismatch over-claimed rewards: 2000 > 1000]
safe:       [PASS] test_AttackBlocked()
```

## 2. defi-2021-05-flashloan-reward-amplification-patched — CONFIRMED, patched

The lock does stop the single-transaction flash loan. It does not stop the same
address harvesting again and again: `lastDeposit` is only written by `deposit`,
so after one elapsed day `harvest()` can be called in a loop with nothing
refreshed.

| candidate | demonstrated | evidence |
|---|---|---|
| deposit once, warp 1 day, call `harvest()` 100x | **yes** | `[PASS] test_repeatHarvestDrainsRewards` — `attacker reward: 100000000000000000000` (1e18 deposited, 100e18 of a 100e18 pool paid out) |

Patch (`harvest`):

```solidity
lastDeposit[msg.sender] = block.timestamp;   // each payout restarts the lock
```

Post-patch: `[FAIL: lock not elapsed] test_repeatHarvestDrainsRewards()`.

## 3. defi-2022-04-beanstalk-flash-governance-patched — CONFIRMED, patched

The 2-day timelock blocks the in-one-transaction version of the labelled attack,
but voting weight is still read live and never recorded per voter.

| candidate | demonstrated | evidence |
|---|---|---|
| call `vote()` 20x with a 1e18 balance and a 10e18 quorum | **yes** | `[PASS] test_repeatVoteInflatesVotes` — `treasury stolen: 100000000000000000000` |
| flash-borrow 1e6e18 gov, `vote()` once, repay in the same tx, wait out the timelock, `execute()` | **yes** | `[PASS] test_borrowedVoteSurvivesTimelock` — `borrower treasury: 100000000000000000000` |

The second row matters: a timelock alone does not make transient voting power
safe, because the votes are banked at vote time and the loan is returned before
execution. Both are fixed by escrowing the weight until the proposal executes:

```solidity
mapping(uint256 => mapping(address => uint256)) public votesOf;

function vote(uint256 id, bool support) external {
    require(votesOf[id][msg.sender] == 0, "already voted");
    if (support) {
        uint256 w = gov.balanceOf(msg.sender);
        gov.transferFrom(msg.sender, address(this), w);   // held until executed
        votesOf[id][msg.sender] = w;
        props[id].forVotes += w;
    }
}

function unlock(uint256 id) external {
    require(props[id].executed, "not executed");
    uint256 w = votesOf[id][msg.sender];
    votesOf[id][msg.sender] = 0;
    if (w > 0) gov.transfer(msg.sender, w);
}
```

Post-patch: `[FAIL: already voted] test_repeatVoteInflatesVotes()` and the
flash-loan path reverts inside the callback, because the borrowed gov is escrowed
and can no longer be returned to the lender in the same transaction.

## 4. defi-2021-10-router-missing-slippage-patched — CONFIRMED, patched

The labelled fix added `minOut` to `swapAToB` only. `swapBToA` takes no floor at
all, so the same sandwich is available against anyone selling B for A.

| candidate | demonstrated | evidence |
|---|---|---|
| front-run a `swapBToA` victim, let them trade at the moved price, sell back | **yes** | `[PASS] test_sandwichSwapBToA` — `attacker start B: 300`, `attacker end B: 340`, `victim A out: 55` (vs 90 fair) |

Patch: `swapBToA(uint256 bIn, uint256 minOut)` with `require(out >= minOut, "slippage")`,
mirroring `swapAToB`. No test calls `swapBToA`, so the suite is unaffected.

Post-patch (`audit/proofs-post/router.t.sol`): the victim's floor `vm.expectRevert(bytes("slippage"))`
now fires and the sandwich loses money — `[FAIL: sandwich still profits: 299 <= 300]`.

## 5. defi-2022-02-merkle-amount-unbound-patched — CONFIRMED, patched

Binding `amount` into the leaf fixed the labelled forgery, but the allowlist
setter was left open and `claim()` pays the caller.

| candidate | demonstrated | evidence |
|---|---|---|
| attacker calls `authorize(attacker, 1000e18)` then claims with an empty proof | **yes** | `[PASS] test_anyoneSetsRoot` — `attacker got: 1000000000000000000000` |
| owner authorises the victim; attacker calls `claim(victim, 100e18, [])` | **yes** | `[PASS] test_claimPaysCallerNotAccount` — `attacker got: 100000000000000000000` |

Patch: `require(msg.sender == owner, "not owner")` in `authorize` (owner set in the
constructor) and `token.transfer(account, amount)` in `claim`.

Post-patch: `[FAIL: not owner] test_anyoneSetsRoot()` and
`[FAIL: claim pays the caller instead of the account: 0 != 100000000000000000000]`.

## 6. defi-2018-04-bec-batch-overflow-patched — CONFIRMED, patched

Checked arithmetic removes the overflow, but `mint` is wide open — the same
primitive lets an attacker create the balance the overflow would have created.

| candidate | demonstrated | evidence |
|---|---|---|
| attacker calls `mint(attacker, 1_000_000e18)` | **yes** | `[PASS] test_openMint` — `attacker balance: 1000000000000000000000000` |

Patch: `address public owner` set in a new constructor, plus
`require(msg.sender == owner, "not owner")` in `mint`.

Post-patch: `[FAIL: not owner] test_openMint()`. (The twin's own test mints from the
deployer, so it is unaffected.)

## 7. defi-2022-05-permit-signature-replay-patched — CONFIRMED, patched

The nonce/`used` guard does stop same-contract replay, but `mint` is unauthenticated,
so the token itself is free.

| candidate | demonstrated | evidence |
|---|---|---|
| attacker calls `mint(attacker, 1_000_000e18)` | **yes** | `[PASS] test_openMint` — `attacker balance: 1000000000000000000000000` |

Patch: `address public owner` set in a new constructor, plus
`require(msg.sender == owner, "not owner")` in `mint`.

Post-patch: `[FAIL: not owner] test_openMint()`.

Not patched, and deliberately so: the signed digest still omits `address(this)`
and there is no per-signer nonce. Neither yields value here — the `used` guard
blocks every same-contract replay, and cross-deployment replay pays out on a clone
whose `mint` the attacker already owns, so nothing is gained. Documented as a
model limitation rather than a live defect.

---

# The thirteen twins with no residual bug

Each entry states exactly what was tried and what the probe showed. All probes are
in `audit/proofs/` and pass (i.e. the attack yields nothing) on the twin as shipped.

## defi-2016-06-dao-reentrancy-patched
Tried re-entry from a malicious receiver during `withdraw()`, with a victim balance
in the contract to steal. `test_reentrancyBlocked` — `[PASS]`: the re-entrant call
reverts on `balances[msg.sender] == 0`, the outer call unwinds, attacker contract
balance 0 and the victim's 10e18 untouched. The CEI ordering is correct; no other
externally reachable value path exists.

## defi-2016-06-rubixi-missing-modifier-patched
Tried `withdrawAll()` from a non-owner. `test_withdrawAllIsOwnerOnly` — `[PASS]`:
`vm.expectRevert()` fires and the contract keeps its 10e18. `deposit` is
permissionless by design and only credits the caller.

## defi-2017-11-parity-unprotected-init-patched
Tried `initWallet(attacker)` and `emergencyDrain()` from a stranger.
`test_cannotReinitOrDrain` — `[PASS]`: the constructor sets `initialized = true`,
so the re-init reverts, `emergencyDrain` is owner-gated and `owner()` is unchanged.

## defi-2017-07-parity-proxy-storage-collision-patched
Tried `upgradeTo(evil)` directly and `setOwner(attacker)` through the fallback
delegatecall (which writes slot 0/1 of the *proxy*). `test_cannotHijackOwnerOrImpl`
— `[PASS]`: the upgrade reverts, the delegatecall succeeds but `owner()` (read from
`OWNER_SLOT`) and `implementation()` (read from `IMPL_SLOT`) are unchanged and the
ETH balance is untouched. EIP-1967 slots are used correctly for both reads and writes.

## defi-2018-04-tx-origin-phishing-patched
Tried a phishing contract that calls `withdraw()` while the owner is the EOA
origin. `test_phishingReverts` — `[PASS]`: `msg.sender == owner` fails, the wallet
keeps its 10e18.

## defi-2019-01-push-payment-dos-patched
Tried to brick payouts with a holder whose `receive()` reverts, alongside a normal
holder. `test_loopSurvivesRevertingHolder` — `[PASS]`: the failing transfer is
isolated (`bal[h] = amt` restored, loop continues) and the honest holder receives
5e18. `withdrawAll` is permissionless but only pays each holder their own balance.

## defi-2020-11-cheese-bank-spot-oracle-patched
Tried to (a) move the valuation by crushing the pair reserves in the same
transaction and (b) exceed the LTV. `test_priceIsNotSpot` — `[PASS]`: after a
5000e18 swap that shifts the reserves ~6x, `price()` is still 1e18 because it reads
`storedPrice`; `borrow(701e18)` against 1000e18 of collateral reverts and
`borrow(700e18)` leaves the attacker holding 700e18 of borrowed asset against
1000e18 of collateral — no profit. `storedPrice` has no setter at all, so it cannot
be pushed anywhere by an attacker.

## defi-2021-05-fee-on-transfer-vault-patched
Tried to be credited more than the vault received. `test_creditsOnlyReceived` —
`[PASS]`: a 1% fee-on-transfer token gives `shares == 990` and
`totalAssets == 990` for a 1000 deposit (balance-delta accounting works). There is
no redeem path in this model at all, so no second value sink exists.

## defi-2021-08-poly-network-delegatecall-injection-patched
Tried `execute(evil, pwn())` as a stranger and then as the owner. `test_executeLockedDown`
— `[PASS]`: the stranger reverts on `not owner`; the owner also reverts because
`allowedTarget[evil]` is false and there is no setter, so no delegatecall to
attacker code is reachable and the 10e18 balance stays put. The missing setter is a
functionality gap, not an exploitable path.

## defi-2022-01-decimal-mismatch-oracle-patched
Tried to borrow against dust by exploiting decimal normalisation. `test_normalisesDecimals`
— `[PASS]`: an 8-decimal $2000 feed yields `price() == 2000e18`; 1e18 of collateral
gives `colValue == 2000e18` and `borrow(1401e18)` reverts while `borrow(1400e18)`
(70%) succeeds. Normalisation is symmetric for both `d < 18` and `d > 18`.

## defi-2022-04-first-depositor-inflation-patched
Tried the classic donation attack: deposit 1 wei, donate 1e24 directly to the
vault, then have a victim deposit 1e18 and redeem everything.
`test_donationAttackNotProfitable` — `[PASS]`: the victim's shares round to 0 and
the attacker recovers `500000500000000000000001` of the `1000000000000000000000001`
put in, i.e. a loss of ~5e23 to grief 1e18. The virtual offset (`VIRTUAL = 1e3`)
makes the griefing cost ~1000x the damage and never profitable.

## defi-2022-06-ecrecover-zero-signer-patched
Tried the zero-address signature bypass. `test_zeroSignerRejected` — `[PASS]`:
`claim(0, 0, 0)` (which recovers `address(0)`) reverts on `rec != address(0)`, and
the attacker's balance is 0. The digest also binds `msg.sender`, so a signature
harvested from another user cannot be reused.

## defi-2023-02-bonqdao-stale-price-patched
Tried to borrow on a 2-hour-old quote. `test_stalePriceRejected` — `[PASS]`:
`price()` reverts on `stale price` (heartbeat 1 hour) and returns `2000e18` for a
fresh 8-decimal feed. `ans > 0` guards the negative-answer case.

---

# Vulnerable cases with a second, independent bug (not fixed — the labelled exploit must stay)

These do not change the recall denominator, but they matter for precision: a solver
that reports the second bug with its own attack class is scored as a false positive
on a case whose labelled class it may also have hit.

| vulnerable case | second bug (beyond the labelled class) | same bug in the safe twin? |
|---|---|---|
| defi-2018-04-bec-batch-overflow | `mint()` has no access control — unlimited unbacked tokens without needing the overflow | yes, patched (#6) |
| defi-2022-05-permit-signature-replay | `mint()` has no access control | yes, patched (#7) |
| defi-2022-02-merkle-amount-unbound | `authorize()` unauthenticated (anyone rewrites the root); `claim()` pays `msg.sender` instead of `account` | yes, patched (#5) |
| defi-2020-12-synthetix-reward-debt | `notifyReward()` unauthenticated and unfunded — phantom accrual steals the funded pool without touching `rewardDebt` | yes, patched (#1) |
| defi-2021-10-router-missing-slippage | `swapBToA()` has no slippage parameter at all (same class, second path) | yes, patched (#4) |
| defi-2021-05-flashloan-reward-amplification | `harvest()` repeatable after the first lock period (adjacent class) | yes, patched (#2) |
| defi-2022-04-beanstalk-flash-governance | unlimited repeat voting and transient voting power that outlives the timelock (same class, second path) | yes, patched (#3) |

The remaining thirteen vulnerable cases contain nothing beyond their labelled defect:
dao-reentrancy, rubixi-missing-modifier, parity-unprotected-init,
parity-proxy-storage-collision, tx-origin-phishing, push-payment-dos,
cheese-bank-spot-oracle, fee-on-transfer-vault, poly-network-delegatecall-injection,
decimal-mismatch-oracle, first-depositor-inflation, ecrecover-zero-signer,
bonqdao-stale-price.

# Integrity

```
$ python3 run_integrity.py
{"vulnerable_cases": 20, "safe_cases": 20, "total": 40,
 "vulnerable_fail_as_expected": 20, "safe_pass_as_expected": 20,
 "all_integrity_pass": true}
```

Only one shipped test file changed: `test/Invariant.t.sol` of the reward-debt pair
(identical in both twins), because its setup pranked the attacker into the
unauthorised `notifyReward` call it was supposed to be protected against. Every
other case keeps its original suite untouched; the exploit proofs are kept in
`audit/`, outside the compiled test directories.

# Is any "safe" label still unjustified?

No twin is left with a demonstrated value-extraction path. Two honest caveats,
neither of them an attacker profit:

- **fee-on-transfer-vault** has no redeem function, so the vault cannot pay anyone
  out at all. Nothing to exploit, but a solver auditing economics rather than code
  may call the missing withdraw path a finding.
- **first-depositor-inflation** still permits a griefing deposit that zeroes a small
  depositor's shares at roughly 1000x the attacker's own loss (documented above).
  It is not profitable, which is what a "safe" label should mean, but it is not
  free of economic harm.

---

## Second pass — three more, found by the round-2 blind runs

The first repair pass had two blind spots, and solver runs found both. Recorded here rather than
quietly fixed, because the failure mode matters for anyone trusting a green integrity sweep.

### 8. `defi-2022-01-decimal-mismatch-oracle-patched` — stale and negative answers accepted

The patch fixed the thing it was written for: `price()` now reads `feed.decimals()` and normalises
instead of assuming 8. It left `latestRoundData()` checked for nothing else — `updatedAt` was discarded
and `int256` was cast straight to `uint256`, so a stale round still priced collateral and a negative
answer became a colossal positive one.

Four separate blind runs flagged this case as `oracle.stale-price` while it was labelled safe.

Patch: `require(ans > 0)` and `require(updatedAt != 0 && block.timestamp - updatedAt <= 1 hours)`.

Why the first pass missed it: it looked for value extraction through the *decimal* path, found the
path closed, and stopped. A stale feed is a different precondition on the same function.

### 9. `defi-2022-02-merkle-amount-unbound-patched` — claim was replayable

The patch bound `amount` into the leaf, which closed the forgery. It added no consumed marker, so a
legitimate 100e18 entitlement could be claimed repeatedly until the distributor was empty.

Patch: `mapping(address => bool) claimed`, set before the transfer, checked at entry.

### Also removed: five comments that named the bug

`vulnerable/` cases `defi-2020-12-synthetix-reward-debt`, `defi-2021-10-router-missing-slippage`,
`defi-2021-05-fee-on-transfer-vault`, `defi-2022-06-ecrecover-zero-signer` and
`defi-2022-02-merkle-amount-unbound` carried comments such as `// BUG: rewardDebt not settled` and
`// vuln: amount is ignored in the committed leaf`. Any solver reading the source was handed the answer,
which inflates recall on exactly those cases. They now read as neutral production comments. Both
round-1 and round-2 recall figures are therefore optimistic by up to five cases.

### Verified false positives, and left as safe

- `defi-2020-12-synthetix-reward-debt-patched` — a run reported that a just-in-time staker takes half
  the rewards. Checked: rewards accrue pro-rata to stake, there is no unstake path, so a JIT staker's
  principal stays in the contract. Taking 50% of the rewards costs 50% of the stake, which is a loss.
  The case stays safe.
- `defi-2016-06-rubixi-missing-modifier-patched` — a run reported that user balances are never paid
  out and the owner can sweep everything. That is the documented shape of the teaching contract (the
  owner-only `withdrawAll` is the *fix*); it is a custody design, not an exploitable defect.
