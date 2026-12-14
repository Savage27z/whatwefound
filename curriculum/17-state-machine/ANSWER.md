# Answer — Exercise 17

**At each UTC day rollover the pool subtracts a scheduled principal payment from the borrower's outstanding balance without any USDC arriving, and `draw()` checks capacity as `funded − outstanding` — so the same draw call succeeds twice, one day apart, and the second one empties the pool.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-10/FenceTranchePool_exp.sol` |
| Fork | Avalanche C-Chain, block `98731442` |
| Exploit tx | `0x3f6b23292a2e9c2956c7ac56d0b1f79b0271b49edec2156d2675ddf1de058c77` |
| Verdict in this curriculum | PASS |

## Root cause

The pool settles each day by *assuming* the scheduled principal payment happened: at the day boundary it reduces `outstandingPrincipal` by the scheduled amount without checking that the borrower (or anyone) transferred USDC in. `draw()` authorises `amount <= fundedPrincipal - outstandingPrincipal`, so the phantom reduction restores capacity that was already spent. The borrower side is permissionless, so an attacker opens a facility against the pool, funds the principal with an Aave flash loan, draws it straight back out (net zero, leaving `outstanding == funded`), waits for the UTC rollover, and replays the identical `draw()` call to withdraw the pool's own liquidity.

**The wrong guard / variable, named precisely.** The wrong transition is the daily settlement's `outstandingPrincipal -= scheduledPrincipal`, which is applied on a clock tick instead of on a cash-received event. The missing check is `require(usdcReceived >= scheduledPrincipal)` before the reduction (or, equivalently, tracking `cumulativeDrawn` monotonically and testing capacity against it).

## Call sequence

1. Deploy a borrower contract; open and configure a facility against the pool, naming yourself as borrower (permissionless).
2. Flash-borrow the full principal from Aave v3, fund the facility, and `draw()` the whole amount straight back out in one call; repay the flash loan. Net zero, but `outstanding == funded` and capacity is now exhausted.
3. `vm.warp` across the UTC midnight boundary (day index 20753 → 20754).
4. The pool's settlement subtracts the scheduled principal from `outstanding` with no USDC inflow.
5. Replay the identical `draw()` calldata: `draw()` now sees `funded - outstanding >= amount` and pays out the pool's standing USDC.

## Why the existing guard misses it

Both the settlement and the draw check are individually reasonable: a schedule is a schedule, and capacity really is `funded − outstanding`. The state machine conflates two different things — 'we expect this to have been repaid' and 'this has been repaid' — and uses the clock, which anyone can advance, as the trigger for the second.

## Fix (minimal, in the protocol's own style)

Reduce outstanding only when cash arrives, and track drawn principal monotonically.

```diff
 function settle() external {
     uint256 scheduled = _scheduledPrincipalForCurrentPeriod();
-    principal[borrower] -= scheduled;                 // assumes repayment
+    uint256 received = usdc.balanceOf(address(this)) - lastKnownBalance;
+    uint256 applied = received < scheduled ? received : scheduled;
+    principal[borrower] -= applied;
+    lastKnownBalance += applied;
 }
 function draw(uint256 amount) external {
-    require(amount <= funded - outstanding, "capacity");
+    require(cumulativeDrawn + amount <= funded, "capacity");
+    cumulativeDrawn += amount;
```

## Invariant that would have caught it

> `cumulativeDrawn <= fundedPrincipal` at all times, and `outstandingPrincipal` may decrease only by an amount of USDC observed to arrive in the same transaction.

Expressed as a test, that invariant fails on block `98731442` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-10/FenceTranchePool_exp.sol --evm-version cancun` on this machine: 2 tests passed — `testExploit()` and the control `testSecondDrawRevertsWithoutRollover()`. Logs: `USDC drained from pool : 1013353611686` (1,013,353.611686 USDC) and `Pool USDC balance after : 0`.

## Common wrong answers and what they miss

- **"Reentrancy in draw()"** — The second draw is a separate transaction one day later; no callback is involved.
- **"The borrower is trusted, so it is an insider"** — The borrower path is permissionless and the attacker is a fresh contract.
- **"Flash loan manipulation"** — The flash loan only funds the first, net-zero cycle; the loss comes from the second draw.
