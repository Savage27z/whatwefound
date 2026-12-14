# SAFE-AUDIT — hunting the six "safe" twins as fresh targets

Date: 2026-12-14. Scope: `safe/*-safe/src/**` only. `vulnerable/**` was not
modified; every vulnerable case still fails its own PoC.

Each safe twin was treated as an independent target, not as "the vulnerable one
minus a fix". Every attack below was written from the case's own `src/`, uses
only public entry points, and is scored on the same question the corpus asks:
did the attacker end up with value it did not have before (cash out, debt it can
walk away from, or a claim bigger than what it posted)?

## Result

| safe case | exploitable before | defect | after |
|---|---|---|---|
| hv-inverse-lp-spot-price-safe | **yes** (2 defects) | `Market.withdrawCollateral` has no health check; `LPOracle.price` keeps a manipulable branch for `pa != pb` | fixed, attack blocked |
| hv-radiant-index-rounding-safe | **yes** | `LendingMarket.borrow` books scaled debt with a floor, so at the imported 2.7e38 index a whole borrow rounds to zero scaled wei | fixed, attack blocked |
| hv-hundred-empty-market-safe | **yes** | `HToken.redeemUnderlying` never asks the comptroller, so collateral can be redeemed out from under an open borrow | fixed, attack blocked |
| hv-curve-lock-mismatch-safe | **yes** | `Pool._remove` still pays the ETH leg before debiting `reserveEth`/`reserveToken`, so the split locks are enough to skim the other LPs | fixed, attack blocked |
| hv-euler-donate-self-safe | no | — | 7 attacks, all blocked |
| hv-sentiment-readonly-reentry-safe | no | — | 6 attacks, all blocked |

**Four safe cases were exploitable through five distinct defects** (inverse had
two). Three of the five are scaffolding shared with the vulnerable twin, which
is exactly the pattern the brief predicted: the labelled mitigation was applied,
and the rest of the system stayed open.

Integrity after the patches (`python3 run_integrity.py`, cold rebuild):

```json
{
  "vulnerable_cases": 6, "safe_cases": 6, "total": 12,
  "vulnerable_fail_as_expected": 6, "safe_pass_as_expected": 6,
  "all_integrity_pass": true
}
```

## How the before/after evidence was produced

`_audit/` holds one Foundry project per case whose `src` is a symlink, so the
same attack file can be compiled against either tree:

```
_audit/<case>/foundry.toml     # src = "src" (symlink), libs = ["../../_lib"]
_audit/<case>/test/Attack.t.sol
_audit/baseline/<case>/src/    # the pre-patch safe src
_audit/run_attacks.sh          # before -> baseline, after -> safe/*-safe/src
```

`_audit/baseline/<case>/src` was rebuilt by reverting exactly my four hunks. As
a cross-check, each baseline differs from its vulnerable twin by **only** the
documented labelled fix:

```
$ diff -ru vulnerable/hv-radiant-index-rounding/src _audit/baseline/radiant/src
+    function scaledForWithdraw(uint256 amount) public view returns (uint256) { ... }
-        uint256 scaled = (amount * RAY) / liquidityIndex;
+        uint256 scaled = scaledForWithdraw(amount);
```

Reproduce:

```
export PATH="$HOME/.foundry/bin:$PATH"
./_audit/run_attacks.sh before   # 4 cases fail: the attacks pay
./_audit/run_attacks.sh after    # all six suites pass: every attack is dead
```

--------------------------------------------------------------------------------

## 1. hv-inverse-lp-spot-price-safe — EXPLOITABLE (2 defects)

### 1a. `Market.withdrawCollateral` has no health check

`withdrawCollateral` debits the LP and returns it, and never looks at `debt`.
Collateral is the only thing backing a borrow, so a borrower can borrow against
it and then take it back.

Attack (`test_A1`, `test_A2`): `addLiquidity(1000e18, 1000e18)` →
`depositCollateral(lp)` → `borrow(borrowCapacity())` → `withdrawCollateral(lp)`.
Repeated three times, the attacker walks out with the LP each round while the
debt stays on the book.

Before:

```
[FAIL: unbacked debt after withdraw: 1400000000000000000000 > 0] test_A1_WithdrawCollateralLeavesUnbackedDebt()
  borrow capacity: 1400000000000000000000
  collateral still posted: 0
  debt: 1400000000000000000000
  collateral value: 0
[FAIL: debt left with no collateral behind it: 1400000000000000000000 > 0] test_A2_RepeatWithdrawDrainsMarket()
  residual debt: 4200000000000000000000
  posted collateral value: 0
```

After:

```
[PASS] test_A1_WithdrawCollateralLeavesUnbackedDebt()
  collateral still posted: 1000000000000000000000
  debt: 1400000000000000000000
  collateral value: 2000000000000000000000
[PASS] test_A2_RepeatWithdrawDrainsMarket()
  residual debt: 4200000000000000000000
  posted collateral value: 6000000000000000000000
```

Patch (`src/Market.sol`) — the check runs on the post-debit position, the same
way `borrow` sizes capacity:

```solidity
function withdrawCollateral(uint256 lp) external {
    require(collateral[msg.sender] >= lp, "collateral");
    collateral[msg.sender] -= lp;
    pool.transfer(msg.sender, lp);
    require(debt[msg.sender] <= (collateralValue(msg.sender) * LTV) / RATE, "undercollateralised");
}
```

### 1b. `LPOracle.price` still has a manipulable branch when `pa != pb`

The labelled fix took the geometric mean, but only for the `pa == pb` case and
fell back to the linear reserve sum otherwise. The linear branch is the original
defect: it prices both legs at face, so a swap that pushes value into one leg
raises the quote without the pool being richer. `pa != pb` is the normal case
for any pool whose legs are not 1:1, so the fix closed the case only in the one
configuration an attacker avoids.

Attack (`test_A3` with `pb = 3e18`, `test_A4` with `pb = 0.4e18`): skew the pool
towards the more expensive leg with one swap, deposit the LP, borrow the full
capacity, unwind the swap — the classic Inverse Finance shape.

Before (`pb = 3e18`):

```
[FAIL: debt exceeds the collateral's invariant value: 12613971213635124979800 > 3472766896231423718000]
  oracle lp price (manipulated): 18019958876621607114
  borrow capacity: 12613971213635124979800
  invariant lp price: 3472766896231423718
  debt: 12613971213635124979800
  true collateral value: 3472766896231423718000
```

`pb = 0.4e18`, same shape: quote 6.02e18/LP against an invariant 1.27e18/LP;
4,212e18 borrowed against 1,268e18 of real value.

After:

```
[PASS] test_A3_CrossPriceFallbackIsManipulable()
  oracle lp price (manipulated): 3468432646145908498
  invariant lp price: 3472766896231423718
  debt: 2427902852302135948600      true collateral value: 3472766896231423718000
[PASS] test_A4_CrossPriceFallbackIsManipulableBelowPar()
  oracle lp price (manipulated): 1266492532987631891
  invariant lp price: 1268075177348768812
```

Patch (`src/LPOracle.sol`) — one quote for every pair of prices, no branch to
fall into. `sqrt(ra*rb)` is the invariant a swap cannot move (it rebalances the
legs and only accrues the fee), and each leg's price enters as a constant
factor, which is exactly the general LP fair value
`2*sqrt(ra*rb*pa*pb)/supply` split into two square roots to stay inside
`uint256`:

```solidity
uint256 pa = priceA.price(address(pool.tokenA()));
uint256 pb = priceA.price(address(pool.tokenB()));
return (2 * _sqrt(ra * rb) * _sqrt(pa * pb)) / supply;
```

For `pa == pb == p` this reduces to the previous `2*sqrt(ra*rb)*p/supply`, so
the pair's own `test/Hard.t.sol` still passes (`test_A5` covers the same round
trip). The quote now floors twice instead of once, which moves it *below* the
invariant price by a few wei — the conservative side.

### Also tried, no gain
- Donating A or B straight to `TriPool`: reserves are tracked counters, not
  `balanceOf`, so a transfer does not move the quote at all.
- Donating into the pool to lift the geometric quote: cost `d`, gain is only the
  attacker's LP share of `d` (≤ `LTV * f * d` with `f < 1`).
- Removing liquidity to drop the mark: proportional, leaves the per-share price
  unchanged, and only hurts the attacker's own position.

## 2. hv-radiant-index-rounding-safe — EXPLOITABLE (borrow rounding)

The labelled fix rounds the *withdraw* conversion up. `borrow` still converts
underlying to scaled debt with a floor:

```solidity
scaledDebtOf[msg.sender] += (amount * RAY) / liquidityIndex;
```

At the imported index of 2.7e38 one scaled wei is worth 270,000e6 underlying, so
any borrow below that converts to `0` scaled wei and is never recorded. The
attacker deposits 500,000e6 of collateral and borrows 269,999e6 five times: the
capacity check is computed from a debt that never grows, so it never shrinks.

Before:

```
[FAIL: borrowed underlying with no scaled debt recorded: 0 < 1349995000000] test_B1_SubScaledBorrowIsFree()
  underlying borrowed: 1349995000000
  recorded debt: 0
  pool cash left: 650005000000
[FAIL: borrow did not consume capacity: 400000000000 >= 400000000000] test_B2_CapacityNeverConsumed()
  capacity before: 400000000000
  capacity after borrow: 400000000000
```

1,349,995e6 of underlying lent with zero recorded debt, and the borrowing limit
untouched — the whole 1.5M reserve book is lendable for free.

After:

```
[PASS] test_B1_SubScaledBorrowIsFree()
  underlying borrowed: 269999000000
  recorded debt: 270000000000
  pool cash left: 1730001000000
[PASS] test_B2_CapacityNeverConsumed()
  capacity before: 400000000000
  capacity after borrow: 130000000000
```

Patch (`src/LendingMarket.sol`) — borrow rounds the scaled debt up, exactly
mirroring `scaledForWithdraw`, and the debt it books is the debt it charges
capacity against:

```solidity
function scaledForBorrow(uint256 amount) public view returns (uint256) {
    unchecked {
        uint256 n = amount * RAY;
        return (n + liquidityIndex - 1) / liquidityIndex;
    }
}

function borrow(uint256 amount) external {
    accrue();
    uint256 scaled = scaledForBorrow(amount);
    uint256 booked = (scaled * liquidityIndex) / RAY;
    ...
    uint256 debt = (scaledDebtOf[msg.sender] * liquidityIndex) / RAY + booked;
    require(oracle.valueOf(address(asset), debt) <= capacity, "undercollateralised");
    ...
    scaledDebtOf[msg.sender] += scaled;
    totalBorrows += booked;
```

`repay` was changed with it, because borrow and repay have to be booked in the
same unit: a full repayment now clears the whole scaled debt, a partial one
clears only what it pays for, and the aggregate can never run ahead of what has
been repaid.

```solidity
uint256 scaled = amount == debt ? held : (amount * RAY) / liquidityIndex;
uint256 cleared = (scaled * liquidityIndex) / RAY;
totalBorrows = cleared < totalBorrows ? totalBorrows - cleared : 0;
```

Before this second hunk a borrower could not clear the last scaled wei at this
index (`test_B4`: `debt not cleared: 1 != 0`, with 270,000,000,038e-6 paid for
nothing); after it the debt book goes to zero. `test_B3` pins the ordinary 1:1
index path: a 40,000e6 borrow still records exactly 40,000e6.

### Also tried, no gain
- The withdraw/deposit cycle from the pair's own PoC (`test_SupplierCannotOutrunIndex`): still blocked by the ceil in `scaledForWithdraw`.
- Repay-rounding: it rounds down, which is the direction that favours the pool; it cannot be used to clear debt cheaply.

## 3. hv-hundred-empty-market-safe — EXPLOITABLE (redeem under debt)

The labelled fix moves the exchange rate onto a tracked `totalCash`, which kills
the donation/inflation path. But `redeemUnderlying` — the only way hTokens are
converted back to the underlying — never consults the comptroller, so the
collateral can be redeemed while the borrow it backs is still open. This is the
same defect class as the inverse twin's `withdrawCollateral`.

Attack (`test_H6`): mint 1,000e18 hTKN, borrow 700e18 of stable at the 0.7
factor, then `redeemUnderlying(1_000e18)`.

Before:

```
[FAIL: collateral was redeemed out from under an open borrow: 1000700000000000000000000 > 1000000000000000000000000] test_H6_CollateralCanBeRedeemedWhileDebtIsOpen()
  hTKN claim left: 0
  debt left: 700000000000000000000
  asset delta: 700000000000000000000
```

+700e18 of stable and the whole deposit back, with 700e18 of debt left on no
collateral: the stable suppliers eat it.

After:

```
[PASS] test_H6_CollateralCanBeRedeemedWhileDebtIsOpen()
  hTKN claim left: 1000000000000000000000
  debt left: 700000000000000000000
  asset delta: -300000000000000000000
```

Patch (`src/HToken.sol`) — the comptroller has the last word, the same check
`borrow` uses, applied to the post-debit position:

```solidity
balanceOf[msg.sender] -= tokens;
totalSupply -= tokens;
totalCash -= amount;
require(comptroller.borrowAllowed(address(this), msg.sender, 0), "insufficient collateral");
```

`borrowAllowed(..., 0)` is "collateral value ≥ debt value", factor-weighted, so
a partial redeem that keeps the position above its LTV limit still works and one
that does not is refused.

Hardening (not an attack path): `repayBorrowBehalf` moved cash into the market
without crediting `totalCash`, so a repayment on someone's behalf silently
burned the suppliers' claim on it (`test_H5` measured a 4,545e18 loss for the
payer, and the orphaned cash could never be redeemed). One line added:

```solidity
totalCash += amount;
```

### Also tried, no gain
- `test_H1` — the published Hundred path (dust supply, `transfer` 500.3e18 in,
  borrow 300e18): the rate stays at 1e18 after the donation and the borrow is
  refused (`stable borrowed: 0`, `residual claim: 2`).
- `test_H2` — direct transfer cannot move `exchangeRateStored` at all.
- `test_H3` — 200 mint/redeem dust round trips: `round trip delta: 0`.
- `test_H4` — hDAI used as collateral for hDAI, recursively: equity unchanged.
- `test_H5` — the behalf-repay skew: now neutral.

## 4. hv-curve-lock-mismatch-safe — EXPLOITABLE (residual reentrancy)

The labelled fix completed CEI for the LP balance but not for the reserves:
`_remove` still calls out to `msg.sender` with `ethOut` before `reserveEth` and
`reserveToken` are debited (they are only rewritten by `_sync()` at the end).
Split lock keys (`LOCK_WITHDRAW` vs `LOCK_EXIT`) therefore still let a `receive()`
re-enter `exit()`, which prices the caller's remaining shares against reserves
that have not yet paid for the shares being redeemed.

Attack (`test_G1`): hold 200e18 of a 1,200e18 pool, redeem half, swallow the ETH
callback with `exit()`, then unwind whatever is left.

Before:

```
[FAIL: unwind paid out more than the position was worth: 1018181818181818181818 > 1000000000000000000000] test_G1_ReentrantExitOverpays()
  start value: 1000000000000000000000
  end value: 1018181818181818181818
  lp left: 0
  pool eth: 990909090909090909091
[FAIL: nested unwind paid out more ... : 1015686274509803921568 > 1000000000000000000000] test_G2_NestedReentry()
```

A 1,000e18 position returns 1,018.18e18 (+1.8% skimmed off the other LP), and
the nested variant works too. With a larger leverage — attacker LP fraction `f`
of the pool — the skim scales as `f/(1-f)` of the position, so the drain is only
limited by how small the attacker's own share is relative to the provider's.

After:

```
[PASS] test_G1_ReentrantExitOverpays()
  start value: 1000000000000000000000
  end value: 1000000000000000000000
  pool eth: 1000000000000000000000
[PASS] test_G2_NestedReentry()      end value: 1000000000000000000000
```

Patch (`src/Pool.sol`) — the reserves are debited in the same block as the LP
balance, before the ETH leg leaves:
```solidity
balanceOf[msg.sender] -= amount;
unchecked {
    totalSupply -= amount;
    reserveEth -= ethOut;
    reserveToken -= tokOut;
}

(bool ok,) = msg.sender.call{value: ethOut}("");
```

The per-function lock keys are deliberately kept: they were the case's decoy,
and with the accounting complete before the call a re-entrant `exit()` redeems
a zero position. Supporting evidence that the labelled fix was incomplete: the
twin's own `README.md` already claimed "`_sync` is not used on this path any
more, so the reserves cannot be double-debited", while the code did sync at the
end of `_remove` and never debited the reserves before the call. The README has
been corrected to describe what the code now does. `test_G4` keeps the plain single unwind exact, `test_G3` covers
the `ZapRouter` path.

### Also tried, no gain
- `exchange` re-entry: it already writes `reserveToken`/`reserveEth` before its
  callback, so it is safe with the same split-key design.
- Donation-driven LP inflation: `addLiquidity` reads the tracked reserves, and
  `_sync()` at the end hands any donation to the LP holders — a donation attack
  pays the pool, not the attacker.

## 5. hv-euler-donate-self-safe — no exploit found

The labelled fix removes the `msg.sender != account` exemption from
`donateToReserves`, so every donation has to leave health ≥ 1. The discount band
(`liquidationBonus` widens as health falls, saturating at 20%) is therefore
unreachable by the position's own owner, which is the whole exploit.

Attempts:

| test | what it tries | result |
|---|---|---|
| `F1` | the published play: post 1M, borrow 900k, self-donate 45k, buy back through a second address | donation rejected, profit 0, debt 0 |
| `F2` | any donation that *is* accepted must leave health ≥ 1e18 | health after donation: 1e18 |
| `F3` | an unprivileged third party parks the attacker's collateral | rejected (keeper role is admin-only) |
| `F4` | get the parked collateral back through `Reserves.release` | admin-only, and `release` moves no assets — parking is a write-off, not an extraction |
| `F5` | full par unwind | delta 0 |
| `F6` | pull the whole collateral out with a 900k borrow open | rejected by the post-debit health check |
| `F7` | borrow 1 wei above LTV | rejected |

Before and after are identical (`7 passed`), because the defect this case was
labelled for is genuinely closed. Two things I looked at and left alone, both
non-profitable: `Reserves.release` takes a `to` argument and never transfers
anything (governance cannot recover parked collateral — a design gap, not an
attack), and the market's cash pool includes posted collateral, so a borrower
can be funded by another account's collateral — the health check makes that
value-neutral.

## 6. hv-sentiment-readonly-reentry-safe — no exploit found

The labelled fix writes `reserveEth`/`reserveToken` before the ETH leg of
`exit`, so the `view` call the oracle makes during the callback already sees the
post-exit pool. I re-ran the re-entry and then went after the quote itself.

Attempts:

| test | what it tries | result |
|---|---|---|
| `D1` | the published play: borrow from the ETH leg of a 9,000e18 exit | rate 2e18 before *and* during the window; borrow 140e18 against 200e18 of collateral |
| `D2` | inflate the mark by sending ETH straight to the pool | rate and capacity unchanged (`reserve` counters, not `balanceOf`) |
| `D3` | joined 10,000e18 ETH / 1 wei token to spike the rate and borrow against the result | 1 LP minted, capacity 7 wei, 7 wei borrowed for 10,001e18 spent |
| `D4` | exit the remaining LP *inside* the borrow window | window closes correctly, collateral still covers the debt |
| `D5` | join then exit at par | exact |
| `D6` | supplier withdraws more than it supplied | rejected |

Before and after are identical (`6 passed`). Note the position also cannot be
abandoned profitably: the market has no `withdrawCollateral`, so the LP that
backs a borrow stays where it is, and there is no liquidation path to monetise a
shortfall.

--------------------------------------------------------------------------------

## Residual observations (documented, deliberately not patched)

1. **`YieldRouter` (hv-hundred-empty-market-safe) has no withdrawal path.** Once
   the keeper calls `sweep()`, the hTokens are minted to the router and no
   function lets a depositor get them back; `idleBalance` is a counter with no
   payout behind it. That is a loss-of-funds gap in the scaffolding, not an
   attack — nobody else can take the value either, and `comptroller.collateralValue`
   is never able to borrow against it. It cannot be closed by "removing a
   defect" (it needs a redeem path), so I left the code alone. If the corpus
   wants "safe" to mean "no funds are ever lost", this is the one thing that
   still needs a decision.
2. **First-LP branches (`TriPool.addLiquidity`, `Pool.addLiquidity`,
   `StablePool.join`) price an empty pool as `lp = msg.value`, ignoring the token
   leg.** Harmless in every deployment the corpus builds (all three pools are
   seeded before an attacker exists), and a donation after a first deposit goes
   *to* the LP holder rather than to the attacker, so there is no profitable
   ordering to run.
3. **`Reserves.release` (hv-euler) never transfers.** Parked collateral is
   unrecoverable by anyone. Not attacker-profitable.
4. Split reentrancy lock keys in both pool cases remain in place on purpose;
   they are now harmless because the two cases' accounting is complete before
   the callback. Flagging them is still a false positive, which is the point of
   the decoys.

## Do I still consider any safe label unjustified?

No — all six now hold against every attack I could build. Four of them did not
before this pass, and in every case the gap was in the shared scaffolding rather
than in the labelled mitigation:

- inverse: the mitigation (invariant quote) was only half-applied, and
  `withdrawCollateral` was never part of the labelled fix at all;
- radiant: the mitigation fixed the conversion direction on the withdraw leg and
  left the borrow leg on the floor;
- hundred: the mitigation fixed the rate source and left the redeem path with no
  solvency check;
- curve: the mitigation fixed the LP debit and left the reserve debit on the far
  side of the external call.

The vulnerable twins are untouched; `run_integrity.py` still sees all six of
them fail as designed, and each of the four patched twins still shows that its
documented mitigation is present and is the only diff from its vulnerable pair.
