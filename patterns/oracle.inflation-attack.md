# oracle.inflation-attack

**When to look for this:** the vault/market is share-based (`ERC-4626`, Compound cToken, aToken-like) and `exchangeRate = totalAssets / totalSupply` — and you are asked whether the *first* depositor, or a depositor of 1 wei, can move that ratio.

## Shape of the bug

Share price is `assets / shares` with integer division, and `assets` includes tokens the contract merely holds (`token.balanceOf(address(this))`), not only accounted deposits. An attacker deposits 1 wei (receiving 1 share), then transfers (donates) a large amount of the underlying directly to the vault, inflating `assets` with `shares == 1`. The next depositor's `shares = assets * totalSupply / totalAssets` rounds **down**, so a deposit smaller than the inflated price minted by the attacker mints **zero** shares — the victim's assets now belong to the attacker's single share. The attacker then redeems 1 share for everything. The Compound-fork variant is the "empty market" case: a market activated with `totalSupply == 0` and a nonzero `cash` (donated before the first mint) lets the first borrower mint shares at an attacker-chosen rate, or borrow against collateral whose value was inflated by the donation. A third variant: `withdraw` burns `assets * totalSupply / totalAssets` rounded *up* while `deposit` rounds down, and a round-trip of many tiny operations extracts the difference.

## Where it lives

- ERC-4626 vaults (especially forks that implement `convertToShares`/`previewDeposit` by hand)
- Compound forks (cToken/aToken): `mint`, `redeem`, `borrowFresh`, `exchangeRateStored`
- Staking/reward pools with `totalStaked` derived from `balanceOf(this)`
- Lending markets listed with zero supply (`_supportMarket` + `_addReserves`)
- Any contract whose `balanceOf(this)` is treated as the denominator of a price

## Smell list

1. `totalAssets()` returns `asset.balanceOf(address(this))` — donations are counted as assets with no `totalDeposited` accounting variable.
2. `convertToShares` / `previewDeposit` computes `assets * totalSupply / totalAssets` with a plain `/`, no `mulDiv` up-rounding, no virtual offset, and no `require(shares != 0)`.
3. No dead-shares / virtual-offset mitigation (OpenZeppelin's `_decimalsOffset`, or minting `1e3` to `address(0)` on first deposit).
4. `initialize`/`first deposit` path that does not require `totalSupply == 0 → assets == 0`; a market can be activated with nonzero `cash`.
5. `bulkTransferToReserves`/`donateToReserves`/`_addReserves` public function that increases `totalAssets` (or `cash`) without minting shares.
6. Compound-fork `exchangeRateStored` used before `accrueInterest`, so the ratio is computable and exploitable within one block.
7. Rounding direction asymmetry: deposits round down, withdrawals round up, and no minimum-size or `shares == 0` guard.
8. `deposit(assets, receiver)` allows `receiver != msg.sender` with no allowance check (lets a griefer front-run with 1 wei in the victim's name).

## Grep / search strings

```bash
rg -n --glob '*.sol' 'balanceOf\(address\(this\)\)'
rg -n --glob '*.sol' 'totalAssets\(\)|convertToShares|previewDeposit|convertToAssets|previewRedeem'
rg -n --glob '*.sol' 'totalSupply\s*==\s*0|totalSupply\(\)\s*==\s*0'
rg -n --glob '*.sol' 'exchangeRateStored|exchangeRateCurrent|accrueInterest'
rg -n --glob '*.sol' '_addReserves|donateToReserves|bulkTransfer|totalReserves'
rg -n --glob '*.sol' 'mulDiv|_decimalsOffset|virtual|DEAD_SHARES|MINIMUM_LIQUIDITY'
```

## Invariants to break

1. `assert(sum(balances) == asset.balanceOf(vault))` after an arbitrary sequence including direct `asset.transfer(vault, x)` — a donation must not change anyone's claim on the vault beyond the donor's.
2. `assert(previewRedeem(previewDeposit(x)) >= x * (1 - tolerance))` for every `x >= 1e6` — a deposit-then-redeem round trip must not lose more than fees + a few wei (the inflation attack breaks this by 100%).
3. `assert(sharesMinted > 0)` for any deposit above the minimum size (no silently-zero share minting).
4. `assert(exchangeRate <= maxReasonableRate)` — an attacker must not be able to push the rate above a sanity band with a donation.
5. After first deposit of `d` wei by the attacker and donation `D`, `assert(victimShares > 0)` for a victim depositing `D/10`.

## Attack recipe

1. Confirm the denominator is `balanceOf(this)` (or that `cash` is donation-inflatable) and that `previewDeposit` rounds down to zero.
2. Front-run the victim's deposit (or simply be first): deposit 1 wei → 1 share (or, on Compound forks, `mint(1)`).
3. `asset.transfer(vault, X)` where `X` is chosen so that `X * 1 / (1 + X) == 0` for the victim's deposit size — i.e. `X >= victimDeposit * totalSupply` (with `totalSupply == 1`, `X ≈ victimDeposit`).
4. The victim deposits and receives 0 shares; their assets are now in the vault's balance backing the attacker's 1 share.
5. `redeem(1)` (or `redeem(type(uint256).max)`) → receive `1 + X + victimDeposit`.
6. Repeat with the next victim, or in the lending-market variant borrow against the inflated `exchangeRate` and default.

## False positives

- OpenZeppelin ERC-4626 with `_decimalsOffset() > 0` or a virtual-shares implementation (Solmate/Solady with `VIRTUAL_SHARES`), which makes the attack cost more than it earns.
- `totalAssets` maintained by an internal accounting variable that a direct transfer cannot change.
- `previewDeposit` reverts when `shares == 0` (this converts theft into a DoS — still worth noting, severity lower).
- Compound v2 mainline with `initialExchangeRateMantissa` and a nonzero `totalSupply` seeded by the deployer.
- Vaults that mint dead shares on first deposit, or that require `assets >= minDeposit`.

## Confirmed examples

1. **Onyx Protocol, 2023-11-01** (Ethereum, $2.1M). A Compound-fork market was exploited through the well-known cToken/`CEther` logic: the attacker used an empty/uninitialised market (donated collateral, then `borrow` at a self-chosen exchange rate) and drained reserves across markets. Reported as the "empty market" bug that has hit Compound forks repeatedly. https://rekt.news/onyx-protocol-rekt
2. **Sonne Finance, 2024-05-14** (Optimism, ~$20M). Two newly listed, near-empty markets were attacked: the attacker donated collateral to move the exchange rate, then borrowed and repeated across markets in one transaction (flash-loan funded). https://rekt.news/sonne-finance-rekt
3. **Radiant Capital, 2024-01-02** (Arbitrum, $4.5M). A Compound-style market's first-deposit rounding path was exploited: the attacker seeded a market with 1 wei and used the rounding of `totalSupply`/`liquidityIndex` when the market had zero supply to mint far more shares than deposited, then borrowed. https://rekt.news/radiant-capital-rekt
