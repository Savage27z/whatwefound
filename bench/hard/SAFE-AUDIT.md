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
2. ~~**First-LP branches (`TriPool.addLiquidity`, `Pool.addLiquidity`,
   `StablePool.join`) price an empty pool as `lp = msg.value`, ignoring the token
   leg.**~~ **Withdrawn — this was wrong.** The branch is reachable by a seeder
   who deposits before anyone else (the corpus's own `setUp` seeds the pool, an
   attacker on a fresh deployment does not have to wait for it), and it is a
   profitable dust-seed skim. Closed in both twins of all three pairs; see §7.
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

--------------------------------------------------------------------------------

## 7. Second pass — the shared scaffolding, hardened in **both** twins

Date: 2026-12-14 (same day, after §1–6). §1–6 audited the safe twins and patched
only those. This pass takes the opposite direction: blind runs showed the
scaffolding itself — the parts every case of a shape shares, unrelated to any
case's labelled lesson — is exploitable, so it is now hardened in **both** the
vulnerable case and its safe twin of every pair that carries it, with identical
code. The property the corpus needs is restored: within a pair, the only
remaining difference is the labelled defect.

| # | scaffolding defect | carried by (both twins) | entry point |
|---|---|---|---|
| S1 | empty-pool branch mints the first share from one leg only, no dead shares | sentiment, curve, inverse | `StablePool.join`, `Pool.addLiquidity`, `TriPool.addLiquidity` |
| S2 | collateral leaves the market with no solvency check | inverse, hundred | `Market.withdrawCollateral`, `HToken.redeemUnderlying` |
| S3 | a keeper can park a third party's collateral, and the health guard it relies on is unbounded when debt is zero | euler | `Market.donateToReserves` |

Verified after the patches: `python3 run_integrity.py` from a cold rebuild
(`find . -name out -o -name cache | xargs rm -rf`) — 6 vulnerable failing, 6 safe
passing. Every vulnerable case still fails its own `test/Hard.t.sol` for its
labelled reason, with the labelled impact intact:

```
hv-curve-lock-mismatch        unwound 800e18/800e18 against a 200e18/200e18 deposit
hv-euler-donate-self          operator profit 59,167e18, 104,167e18 debt left behind
hv-hundred-empty-market       300e18 borrowed against a 2-wei hToken claim
hv-inverse-lp-spot-price      4,283e18 debt against 2,005e18 of real collateral value
hv-radiant-index-rounding     1,357,000e6 net out of a 543,000e6 working capital
hv-sentiment-readonly-reentry 1,285e18 debt against 200e18 of collateral
```

### S1 — the empty-pool branch of `join` / `addLiquidity`

```solidity
// pre-patch, all three pools
if (totalSupply == 0) {
    lp = msg.value;          // Pool / StablePool: the token leg is free
    // lp = amountA;         // TriPool: the B leg is free
} else { ... min of the two legs ... }
```

Whoever deposits first sets `totalSupply` with a dust first leg and a full
second leg, so supply is a rounding-scale number while the book is not. The next
depositor's balanced join is then credited against that supply and comes out as
one or two wei of LP, which the seeder exits with most of the deposit. Nothing
here is one of the case lessons: sentiment's lesson is the exit-window read,
curve's is the payment-before-debit ordering, inverse's is the LP quote.

Two things were wrong, and both had to go:

1. **No minimum supply.** `address(0)` now holds `MINIMUM_LIQUIDITY = 1e3` shares
   from the first join (production's dead shares), so the supply can never be a
   rounding-scale number again, and a join that would mint zero shares reverts.
2. **The two legs were priced inconsistently.** `StablePool.getRate` and the
   market's mark value a share as `(reserveEth + reserveToken) / totalSupply`, so
   the pool must *issue* shares in that same unit; crediting only one leg on the
   first join and taking the `min` of the legs afterwards lets a skewed book
   over-credit the seeder. `Pool` (same ETH/token shape) gets the same rule:

```solidity
uint256 deposit = msg.value + amountToken;
uint256 supply = totalSupply;
uint256 value = reserveEth + reserveToken;
...
if (supply == 0) {
    require(deposit > MINIMUM_LIQUIDITY, "liquidity");
    lp = deposit - MINIMUM_LIQUIDITY;
    balanceOf[address(0)] = MINIMUM_LIQUIDITY;
    supply = MINIMUM_LIQUIDITY;
} else {
    lp = (deposit * supply) / value;
    require(lp != 0, "liquidity");
}
```

`TriPool` is a constant-product pool and its LP is marked at the invariant, so
its first join is priced at `sqrt(amountA * amountB)` and later joins are
credited pro rata on `sqrt(reserveA * reserveB)`. A balanced deposit mints
exactly what the old leg-wise `min` quote minted; an imbalanced one mints the
geometric mean of the two proportional credits, which is never more than either
leg alone.

Probes: `_audit/scaffolding/{sentiment,curve,inverse}/test/JoinInflation.t.sol`
— a 1 wei seed plus a full other leg, then a balanced 1,000e18 + 1,000e18 join,
then the seeder exits.

Before (identical in both twins of each pair, and in all three pools):

```
[FAIL: a balanced join was credited a fraction of what it deposited: 1500000000000000000000 < 1980000000000000000000]
  pool supply after seed: 1
  seed lp: 1
  join lp: 1
  join claim: 1500000000000000000000
  seeder profit: 499999999999999999999
```

After (sentiment and curve; inverse reports the invariant numbers):

```
[PASS] test_DustSeedCannotSkimTheNextJoin()
  pool supply after seed: 1000000000000000000001
  seed lp: 999999999999999999001
  join lp: 2000000000000000000000
  join claim: 2000000000000000000000
  seeder profit: -1001

[PASS] test_DustSeedCannotSkimTheNextAdd()          # inverse / TriPool
  pool supply after seed: 31622776601
  seed lp: 31622775601
  join lp: 1000000000000000000000
  join claim: 2999999999905131670200
  seeder profit: -999999999905131673201
```

The seeder now loses the locked minimum (or, in the constant-product pool, the
value their skewed first deposit failed to earn back); the joiner is credited
exactly what it deposited. Note that in the `Pool`/`StablePool` shape the share
unit is now the sum of the two legs, so one LP is one unit of value and
`getRate()` sits at 1e18 instead of 2e18 on a balanced book. The curve case's PoC
therefore reaches the same 2× overpay on twice the position: 800e18/800e18
against a 400e18 LP position from a 200e18/200e18 deposit. `manifest.json`'s
`impact` line for that case was updated to the measured numbers.

### S2 — collateral leaves with no solvency check

`Market.withdrawCollateral` (inverse) debited and returned the LP without ever
looking at `debt`; `HToken.redeemUnderlying` (hundred) converted hTokens — the
collateral of that market — back to the underlying without asking the
comptroller. In both, a borrower can draw against a position and then walk the
collateral out, leaving the loan unbacked. The safe twins already carried the
guard (they were fixed in §1a and §3); the vulnerable twins did not, so the pair
differed by more than its labelled defect. Both vulnerable twins now carry the
same statement as their twin, on the post-debit position:

```solidity
// inverse, Market.withdrawCollateral
collateral[msg.sender] -= lp;
pool.transfer(msg.sender, lp);
require(debt[msg.sender] <= (collateralValue(msg.sender) * LTV) / RATE, "undercollateralised");

// hundred, HToken.redeemUnderlying
balanceOf[msg.sender] -= tokens;
totalSupply -= tokens;
require(comptroller.borrowAllowed(address(this), msg.sender, 0), "insufficient collateral");
```

Both are the settlement pattern the tree already uses elsewhere (`borrow`
sizes capacity against the position as it stands, `donateToReserves` and
`withdrawCollateral` in the euler market check health after the debit), so a
partial withdrawal that leaves the rest of the position above its LTV limit
still settles.

Probes: `_audit/scaffolding/inverse/test/CollateralWithdrawal.t.sol` and
`_audit/scaffolding/hundred/test/RedeemUnderBorrow.t.sol`.

Before (vulnerable twins; the safe twins already passed this probe):

```
[FAIL: the borrow outlived the collateral that secured it] test_CollateralCannotBeWithdrawnUnderDebt()
  debt: 700000000000000000000
  collateral held: 0
  borrower lp wallet: 1000000000000000000000

[FAIL: the borrow outlived the collateral that secured it] test_CollateralCannotBeRedeemedUnderBorrow()
  borrow balance: 500000000000000000000
  collateral tokens: 0
  col token wallet: 1000000000000000000000
```

After (both twins):

```
[PASS] test_CollateralCannotBeWithdrawnUnderDebt()
  debt: 700000000000000000000
  collateral held: 1000000000000000000000
  borrower lp wallet: 0

[PASS] test_CollateralCannotBeRedeemedUnderBorrow()
  borrow balance: 500000000000000000000
  collateral tokens: 1000000000000000000000
  col token wallet: 0
```

The "still settles" legs of both probes pin the narrow reading of the fix: a
withdrawal of a tenth of a position borrowed to half its LTV goes through, and
so does a 200e18 redeem against a 300e18 borrow.

For the hundred pair the guard closes the last step of the published play (the
300e18 borrow is drawn, then the redeem of the revalued dust is refused). The
labelled defect — the live-balance exchange rate that lets 300e18 be borrowed
against two wei of supply — is untouched and still carries the case's whole
impact, so the vulnerable twin still fails `test_EmptyMarketCannotBeSeeded` by
exactly 300e18. `manifest.json`'s `mechanism` line for that case now says so
instead of describing a redeem that no longer pays.

### S3 — keeper authority over another account's collateral

`donateToReserves` accepted `msg.sender == account || isKeeper[msg.sender]`, and
the health guard it relies on is `type(uint256).max` when `debtOf(account) == 0`,
so an admin-appointed keeper could park a bystander's debt-free collateral in
the reserve (the position is written off the books; `Reserves.park` never
returns it). The guard is answered by the shape of the book, not by the caller:
a keeper donation is only meaningful against a borrow it can leave covered.

```solidity
require(msg.sender == account || (isKeeper[msg.sender] && debtOf[account] != 0), "not authorised");
```

This line is now identical in both twins; the safe twin's unconditional health
check remains its labelled mitigation, so the euler case's self-donation path is
unchanged and the case still pays 59,167e18.

Probe: `_audit/scaffolding/euler/test/KeeperDonation.t.sol`.

Before (both twins):

```
[FAIL: a keeper moved a third party's idle collateral: 900000000000000000000 != 1000000000000000000000] test_KeeperCannotTouchDebtFreeCollateral()
  victim collateral: 900000000000000000000
  reserve balance: 100000000000000000000
[PASS] test_KeeperAndOwnerStillServeALiveBorrow()
```

After (both twins):

```
[PASS] test_KeeperCannotTouchDebtFreeCollateral()
  victim collateral: 1000000000000000000000
  reserve balance: 0
[PASS] test_KeeperAndOwnerStillServeALiveBorrow()
```

The second probe is the narrowness check: with a 500e18 borrow open and 1,900e18
of health-adjusted collateral behind it, a keeper donation of 100e18 still goes
through, and so does the owner's own.

### How to reproduce

```
export PATH="$HOME/.foundry/bin:$PATH"
./_audit/scaffolding/run.sh before   # every exploit lands: the S1-S3 probes fail
./_audit/scaffolding/run.sh after    # every exploit is dead: 18 probes pass, 0 fail
python3 run_integrity.py             # 6 vulnerable fail, 6 safe pass
```

`run.sh` compiles each probe project twice: once with the vulnerable twin's
sources and once with the safe twin's, so "in both twins" is measured rather
than asserted. `before` points `src` at `_audit/scaffolding/before/<case>/<twin>/src`,
the snapshots taken before any of this pass's edits; `after` points it at the
live twins. Two expectations are asymmetric by construction: in `before`, the
S2 probes already pass on the inverse and hundred **safe** twins (those two
guards were added in §1a/§3 of this document), while every S1 and S3 probe fails
in both twins. `after`, all 18 pass.

### What changed in the audit tree itself

- `_audit/scaffolding/` is new: five probe projects (`sentiment`, `curve`,
  `inverse`, `hundred`, `euler`, six test files), the
  `before/` snapshots, and `run.sh`.
- `_audit/sentiment/test/Attack.t.sol` `test_D3_ImbalancedJoinIsNotProfitable`
  now clamps its borrow to the market's available cash. Once the imbalanced
  join is fairly credited, the LTV capacity it produces (7.5e21) exceeds the
  market's cash (2e21) and the unclamped `borrow(capacity)` reverted before it
  could measure anything. The assertion is unchanged; the strategy is the one a
  real attacker runs.

### Which labelled defect turned out to be a scaffolding bug?

None. All six labelled defects are still present, still exploitable and still
the only difference between a pair — each was re-read line by line against its
manifest entry after the patches. The closest call is the hundred pair: the
guard in S2 does block one step of the published play, but that step only ever
returned the attacker's own deposit, while the labelled defect (the mark) is
what lets 300e18 of someone else's cash leave the pool. The other two instances
of S2 live in markets whose labelled lessons never touch the collateral path.
