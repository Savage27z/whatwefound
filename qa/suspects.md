# Suspects — fabricated, misattributed, or structurally wrong, not disproved

Ordered by how much damage I think the record does to a learner. None of these went into `corrections.jsonl`, because I could not fetch a source that *states* the correct value. Each entry says what would settle it.

---

## 1. `polkadot-2024-01` … `polkadot-2024-08` — 8 "findings" that appear to be invented, not disclosed

`polkadot-2024-01-underbenchmarked-weight-fee-bypass`, `-02-storage-exhaustion-missing-deposit`, `-03-unsigned-extrinsic-replay`, `-04-insecure-randomness-lottery`, `-05-xcm-transact-origin-escalation`, `-06-reachable-panic-in-on-initialize`, `-07-release-build-wrapping-arithmetic`, `-08-batch-extrinsic-error-handling-partial-apply`.

**Why suspect:** every one is dated to a specific month (2024-01 … 2024-08) — implying a specific disclosure on a specific date — but every reference is `https://security.parity.io/top` or the `paritytech/polkadot-sdk` repo root. Neither page names any of these issues. The dates march one per month, which looks like a generator filling a calendar rather than eight real advisories. Substrate genuinely has patterns like these (unbenchmarked weights, `on_initialize` panics, batch extrinsic semantics), so the *content* is plausible; the framing as dated events is what I doubt.

**What would settle it:** search the Polkadot/Substrate security advisories feed (`security.parity.io`), the `polkadot-sdk` GHSA list, and the Web3 Foundation's published advisories for any advisory naming XCM `Transact` origin escalation or unsigned-extrinsic replay in those months. If none exists, these should be re-kinded to un-dated `pattern` records or dropped.

## 2. `sui-move-2024-*` and `sui-move-2025-01-*` — 10 records of the same shape

`sui-move-2024-01-admincap-copy-drop-public-constructor`, `-02-witness-drop-forgeable-mint`, `-04-unbounded-vector-shared-object-dos`, `-05-privileged-fun-declared-public`, `-06-upgradecap-shared-object`, `-09-pyth-sui-price-no-timestamp-check`, `-10-ed25519-verify-message-not-bound`, `-11-hot-potato-struct-with-drop`, `-12-dynamic-field-key-type-collision`, `sui-move-2025-01-shared-object-fee-parameter-frontrun`.

**Why suspect:** same pattern — a concrete month, `kind: finding`, and references limited to `docs.sui.io`, `move-language.github.io`, `anchor-lang.com` and repo roots. No Move audit, contest, or GHSA is cited. `sui-move-2025-01-shared-object-fee-parameter-frontrun` in particular cites `https://docs.sui.io/concepts/transactions`, which **404s**.

**What would settle it:** a Sui/Mysten advisory, an OtterSec/Zellic write-up, or a contest finding for any of these ten. Absent that, they are vulnerability-class notes wearing a date.

## 3. Nine `kind: incident` records whose only references are specs and wiki indexes

`evm-2017-finding-short-address-erc20-calldata` (dated 2017-04-01), `evm-2018-finding-erc20-approve-race` (2018-01-01), `evm-2018-finding-timestamp-dependence-draw` (2018-06-01), `evm-2017-10-smartbillions-blockhash-lottery` (2017-10-01), plus `bitcoin-2010-08-…`, `bitcoin-2013-03-…`, `bitcoin-2014-02-…`, `eos-2018-09-eosbet-fake-token-transfer`, `evm-2018-10-spankchain-channel-withdraw-reentrancy`.

The first four are the problem. The ERC-20 approve race and timestamp dependence are *classes*; dating them `2018-01-01` and `2018-06-01` and calling them `incident` invents events. The SmartBillions exploit is real but 2017-10-01 is a placeholder date and the cited SWC-120 page does not mention SmartBillions.

**What would settle it:** whether any of the four have a specific deployer, transaction, or victim protocol attached. The SmartBillions case does have one (September 2017, ~4,000 ETH) — if that checks out, the record needs a real date and a real reference, not a new record.

## 4. `evm-2021-06-thorchain-router-internal-tx-memo` — conflates two THORChain hacks

Date `2021-07-15`, loss `$8,000,000`, id says `2021-06`. THORChain was hit on **2021-07-15 for ~$5M** and again on **2021-07-22 for ~$8M** (both in DeFiLlama). The record takes the second hack's amount and the first hack's date, and its id takes a third month. Its twin `cosmos-2021-07-thorchain-bifrost-router-override` correctly has $5M on 2021-07-15.

**What would settle it:** THORChain's own incident reports for both dates. I expect this should become either the 07-15/$5M event (and then it is a pure duplicate) or the 07-22/$8M event (and then its date is wrong).

## 5. `evm-2024-03-woofi-price-key` — wrong loss *and* wrong failure class

Corrected for `loss_usd` and `chain` in `corrections.jsonl`. I did **not** touch `attack_class: infra.key-compromise`, because rekt does not say what the primitive was — it calls it a "flash loan attack" and DeFiLlama classifies it "Oracle Manipulation". But this record's `root_cause` invents an admin key: "The attacker obtained that key and set WOO's price to ~0, then swapped dust WOO for the pool's USDC/ETH and drained ~$85M **across chains**". Its own twin record `evm-2024-03-woofi-spmm-price-manipulation` describes an sPMM price manipulation on Arbitrum for $8M, which matches rekt and DeFiLlama.

**My read:** this is a fabricated variant of a real incident — a plausible-sounding key-compromise story bolted onto the wrong number. It should probably be **deleted as a duplicate** rather than corrected. **What would settle it:** WOO's own post-mortem, which I could not retrieve.

## 6. `evm-2022-07-nirvana-ana-flash-mint` — wrong id prefix, duplicate of a Solana record

`chain: ["solana"]` but the id starts `evm-`, and `solana-2022-07-nirvana-stale-amm-price-flashloan` (same date, $3,574,635 vs this one's $3.5M) is the twin. Nirvana Finance ran on Solana only. The `evm-` prefix will mis-sort it in any EVM shard.

**What would settle it:** nothing further — this is a mechanical id defect. I left it because renaming ids is your cross-reference decision.

## 7. `evm-2023-11-mevbot-smartvault-unauth-swap` vs `evm-2023-11-mevbot-0x8c2d-unauth-withdraw` — maybe not duplicates

Clustered together ($2.0M on 11-07 vs $365k on 11-12) by my protocol+month heuristic, but they are five days apart and describe different targets. I suspect these are two genuinely separate MEV-bot incidents and the cluster is a false positive of my heuristic — flagging so you do not delete either on my numbers.

**What would settle it:** the two PoC files' target addresses (`0x8c2d…` vs whatever the first names). If the contracts differ, keep both.

## 8. `evm-2022-06-meter-bridge-credit-without-deposit` vs `evm-2022-02-meter-bridge-unbacked-native-wrap`

One event (Meter, 2022-02-05/06) recorded twice at $4.4M and $4.3M, both `bridge.mint-authorization`. DeFiLlama says $7.7M for Meter on 2022-02-06. The worse problem is that the second record has **no live reference**: `blog.chainsafe.io/breaking-down-the-meter-io-hack-…` 404s and `moonriver.moonscan.io/tx/…` refuses connection. The first record's refs are SlowMist + rekt leaderboard (generic).

**What would settle it:** Meter's own postmortem, or an archived copy of the ChainSafe write-up (Wayback).

## 9. Loss figures that are defensible but sit >25% from DeFiLlama — flagged per the brief

Not errors, listed so nobody "fixes" them by mistake:

| record | corpus | DeFiLlama | why the corpus stands |
|---|---|---|---|
| `evm-2025-09-uxlink-multisig-delegatecall` | $41M | $11.3M | Blockscope's ledger-level attribution confirms ~$41M realized; Cyvers said $11.3M initial, Hacken >$30M |
| `offchain-2022-11-ftx-alameda-customer-funds` | $8B | $70k | DeFiLlama's FTX row is not a loss figure |
| `evm-2022-05-terra-ust-luna-mint-redeem-reflexivity` | $40B | $4.31M | DeFiLlama's Terra row measures an unrelated flash event |
| `evm-2021-06-iron-finance-titan-partial-collateral` | $2B | $170k | $2B is the TVL collapse; DeFiLlama's 2021-03 Iron entry is a different event |
| `evm-2021-03-paid-network-unguarded-mint` | $27M | $27M | matches rekt's "Total Rugged Amount" |
| `evm-2024-05-gala-games-admin-mint` | $216M | $22.3M | $216M is 5B GALA at pre-crash price; $22.3M is what was actually sold. Both are real, scope unmarked |
| `evm-2023-02-bonqdao-tellor-spot-manipulation` | $120M | $1.8M | $120M is the nominal BEUR/ALBT inflation, and is what most write-ups report |
