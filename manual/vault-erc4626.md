# Vault / ERC-4626

Covers tokenised vaults (ERC-4626 and its many non-conforming cousins), yield aggregators
with strategies, and any "deposit → shares → withdraw" contract. The defining property:
**share price = totalAssets / totalSupply**, and `totalAssets` is usually
`token.balanceOf(vault) + Σ strategy.reportedAssets()`. Every finding is a way to move one
of those terms without moving the other.

## Threat model

| Actor | Capital | Txs | Goal |
|---|---|---|---|
| First-depositor / inflation attacker | 1 wei + a donation ≥ the victim's deposit | 2 (deposit, donate) or 3 (+ redeem) | Make the next depositor's shares round to 0, then redeem the donation + victim's funds |
| Donation attacker against a strategy | one transfer | 1 | Inflate `totalAssets` so a *later* `deposit` mints fewer shares to the protocol's own fee recipient (grief) or so a flash deposit/withdraw round-trips profitably |
| Round-trip attacker | flashloan | 1 | `deposit → harvest/manipulate → withdraw` inside one tx when the vault prices unrealised rewards |
| Hook token attacker | malicious/ERC777 token | 1 | Re-enter `deposit`/`withdraw` before shares are minted/burned (CEI violation) |
| Fee-on-transfer token depositor | dust | 1 | Vault credits `amount` but receives `amount - fee`; share price drifts down, later withdrawers lose |
| Vault owner / strategy manager | role | 1 | Change fee recipient, pause, or swap strategy while users are exposed |

The inflation attack is a *conditional* severity, not a blanket one: it needs (a) no
dead-shares/virtual-offset defence, (b) a victim deposit large enough to be profitable after
gas, (c) the attacker able to front-run the first deposit. If deposits are gated by an
allowlist or a keeper deposits the first wei atomically, the same code is QA. **Write that
condition into the finding; it is what decides High vs Critical.**

Sources: https://docs.openzeppelin.com/contracts/4.x/erc4626 ; https://github.com/transmissions11/solcurity

## Asset flow map

```
user --asset--> vault (token.balanceOf(vault))
                  |
                  |-- totalAssets() = balanceOf(vault) + Σ strategy.totalAssets()
                  |                        ^          ^
                  |                        |          └── often `want.balanceOf(strategy)` + pending rewards
                  v                        └── donation lands here, instantly
              shares minted = assets * totalSupply / totalAssets   (rounds DOWN)
                  |
              withdraw: assets = shares * totalAssets / totalSupply  (rounds DOWN for user)
                  |
                  v
              strategy --deposit--> AMM/lending → yield token
                        --harvest--> rewards → swap → add to strategy assets → totalAssets up
```

The three exploitable seams:
1. **`balanceOf` is in `totalAssets`.** A plain `transfer` to the vault (or the strategy) is a
   price move with no shares minted. There is no way to make this safe while the getter reads
   balances — the defence is a virtual offset/dead shares, or leaving `balanceOf` out.
2. **Rounding direction.** `deposit` rounds shares *down* (good for the vault), `redeem`
   rounds assets *down* (good for the vault), `mint` rounds assets *up*, `withdraw` rounds
   shares *up*. Any implementation that rounds the wrong way on either leg leaks value
   systematically. Check all four functions separately; forks frequently get two right.
3. **Unharvested rewards inside `totalAssets`.** If the value of pending rewards is counted
   (`pendingRewards()` added to assets) the price is manipulable by whoever can trigger the
   reward accrual in the same block.

## The 12 questions that find most criticals here

1. **Can the exchange rate be moved between a deposit and a withdraw in one transaction?**
   Enumerate every writer of `totalAssets` and `totalSupply`; any of them reachable by a
   `transfer` or a permissionless `harvest` in the same tx is the primitive.
2. **Is the first share price pinned?** Look for one of: `if (totalSupply == 0) mint(DEAD_SHARES)`,
   a virtual offset (`+1` in both numerator and denominator, OZ's `_decimalsOffset`), or an
   `initialSharePrice` constant. None of the three ⇒ inflation attack is live.
3. **Is the donation profitable?** Compute exactly: attacker deposits 1 wei (1 share), donates
   `D`; victim deposits `V`; victim shares `= floor(1 * V / (D + V))`. Victim gets 0 shares iff
   `D >= V`. So the attack is only profitable when `D >= V`, i.e. the attacker must risk a
   donation at least as large as the victim's deposit — that is the number to report.
4. **Do `previewDeposit`/`previewRedeem` and the state-changing functions agree?** A vault
   whose `previewRedeem` ignores fees (or a pending-loss accrual) lets an integrator compute
   a wrong `minOut`, and lets a user `redeem` for more than `preview` promised — the gap is
   the finding.
5. **Is `maxWithdraw`/`maxRedeem` honest about liquidity?** If a strategy is paused or
   illiquid but still counted in `totalAssets`, `maxWithdraw` returns the full claim and the
   withdrawal reverts — permanently, for everyone. That is a freeze finding (High/Critical
   depending on whether the strategy can be unpaused).
6. **Is `deposit` CEI-correct?** Shares must be minted before any external call out, or the
   asset must be pulled and *then* shares minted with a reentrancy guard. `deposit(assets) →
   transferFrom(victim) → [ERC777 hook] → _mint(shares)` re-enters `deposit` with the
   pre-mint share price.
7. **Are fee-on-transfer tokens credited at `amount` or at the received delta?** Use
   `balanceAfter - balanceBefore`. Otherwise the vault's `totalAssets` is overstated by the
   fee, and every subsequent withdrawer is short.
8. **Can `harvest`/`report` be called by anyone with an attacker-chosen value?** A
   `report(uint256 profit, uint256 loss)` with no accounting checks lets a caller set
   `totalAssets` arbitrarily — instant share-price control.
9. **Does the vault's fee logic use shares or assets, and is the fee minted before or after
   the price update?** A fee minted against the pre-harvest price gives the fee recipient a
   free claim on the harvest; minted post-update, it is correct.
10. **Is `totalAssets` monotone non-decreasing except for losses, and are losses reported
    before withdrawals?** A strategy loss reported *after* a user withdraws is value
    transferred from remaining holders to the exiting one.
11. **Does the vault accept its own shares as an asset (recursion)?** `asset == address(this)`
    or a strategy that deposits into the same vault creates a price-feedback loop that can be
    driven to make shares infinitely valuable (then borrowed against).
12. **Is `redeem` blocked by `totalSupply` changes during the burn?** Burning before computing
    the asset payout, with `totalSupply` read *after* the burn, pays out more than pro-rata —
    a one-line ordering bug that recurs in hand-rolled vaults.

Sources: https://github.com/crytic/building-secure-contracts ; https://eips.ethereum.org/EIPS/eip-4626

## Invariant catalogue

```solidity
// I1 — shares never claim more than the vault holds
assert(convertToAssets(totalSupply) <= totalAssets());

// I2 — donation without minting must not change share price
uint256 p0 = convertToAssets(1e18);
asset.transfer(address(vault), 1e18);
assert(convertToAssets(1e18) == p0);              // FAILS on every balanceOf-based vault

// I3 — round-trip never profits
assert(redeem(deposit(V, u), u) <= V);             // must hold for all V >= 1 and all blk.timestamp

// I4 — accounting equals custody
assert(totalAssets() >= asset.balanceOf(address(vault)) + Σ strategy.maxRealizableAssets());

// I5 — no share can be minted without an asset inflow of at least its value
for all txs: assetsIn(tx) + accruedYield(tx) >= assetsOf(sharesMinted(tx));

// I6 — the first depositor cannot set the price
assert(convertToAssets(1) >= 1);                   // inflation guard / dead shares / virtual offset

// I7 — reconciliation per user
assert(Σ userShares == totalSupply);
```

I3 is the fuzz target: `deposit(1..1e30)` then `redeem` in the same block, with a donation of
`0..1e30` injected between, must never return more than deposited.

## Known-loss table

| Bug class | Typical loss | Examples |
|---|---|---|
| First-depositor / empty-market inflation | one market, $1M–$20M | **Hundred Finance** 2023-03, ~$7M; **Sonne Finance** 2024-05, ~$20M (Compound-style share accounting, not 4626, same primitive) |
| Deposit-path reentrancy in a vault over a callback token | vault TVL | **Orion Protocol** 2023-02, ~$2.9M (reentrancy in a 4626-style deposit into a swap router) |
| Strategy accounting / share price manipulation | pool TVL | **Rari Capital Fuse** 2022-05, ~$80M (reentrant share accounting in a Compound fork) |
| Unharvested-reward inflation of `totalAssets` | bounded by reward size, repeatable | recurring audit class; no single flagship public incident |
| Fee-on-transfer deposit credit | slow drift, ~fee × volume | recurring audit class |

Note the pattern: the *generic* ERC-4626 inflation bug is old and has no single famous
mainnet incident because audited templates ship dead shares; the same primitive keeps
reappearing in **custom** share accounting (Compound forks, LP-staked vaults, `xERC20`
wrappers). Hunt the hand-rolled `exchangeRateStored`, not the OZ base.

Sources: https://rekt.news/leaderboard/ ; https://docs.openzeppelin.com/contracts/4.x/erc4626#inflation-attack

## Where reviewers waste time

- **ERC-4626 spec-conformance edge cases** for unrealistic inputs (`previewDeposit(0)`,
  `maxDeposit(receiver) == type(uint256).max`) — valid QA, never critical.
- **`decimals()` offset aesthetics** — the offset is a security parameter, but its *presence*
  is what matters; a 3-decimal offset vs 6 is a QA comment.
- **Re-deriving the OZ `_convertToShares` code path** — read the three lines that differ from
  upstream instead.
- **Access control on `harvest`** — "anyone can harvest" is usually *intended* (keeperless).
  The finding is "anyone can harvest *with a caller-supplied profit value*".
- **Event emission / `Deposit`/`Withdraw` log correctness** — QA.
- **Vault owner fee limits** — the only interesting question is whether the fee can be changed
  on existing deposits retroactively (then it is theft-by-governance, still usually in the
  trust-assumptions section unless unbounded).

## Reportability test

**Critical**: an unprivileged attacker takes assets belonging to a *different* depositor, or
mints shares without an asset inflow, with the 2-tx sequence and the exact `D >= V` bound.
The strongest version of the inflation report includes the profit formula
`profit = V - (attacker shares redeemed)` and the gas cost.

**High**: round-trip leak bounded per tx but loopable; a strategy loss reported after
withdrawal (transfer from stayers to leavers); fee-on-transfer underfunding that grows with
volume.

**Medium**: `maxWithdraw` overstating liquidity with a bounded unpause path; preview/actual
divergence with no direct theft.

**QA**: "no slippage protection on `deposit`" *unless* the vault exposes a same-tx price move
(then it is High); "shares are transferable and could be traded at a wrong price" (user
error); "the owner can pause" (trust assumption).

**Rejected as "known issue"**: sponsors cite the OZ docs. The counter is specificity —
"`_decimalsOffset()` is 0 in `VaultV2.sol:41` and the first depositor path in
`initialize()` is reachable by anyone, so `D = V` gives a 100% loss to the first
non-attacker depositor". Known *class* ≠ known *instance*.

Sources: https://immunefi.com/immunefi-vulnerability-severity-classification-system-v2-3/ ; https://docs.code4rena.com/awarding/judging-criteria/severity-categorization
