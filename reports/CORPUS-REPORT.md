# Corpus report

- records: **1435** (835 incidents, 600 findings)
- tracked losses: **$96,457,181,574**
- replay status: not-applicable 843, unverified 521, ran 71
- confidence: high 806, medium 514, low 115

## Where the money actually went, by attack class

| class | records | tracked loss |
|---|---:|---:|
| `logic.self-reference` | 7 | $48,008,532,000 |
| `infra.key-compromise` | 64 | $11,158,840,000 |
| `design.liquidity-crisis` | 12 | $10,200,000,000 |
| `design.incentive-mismatch` | 25 | $10,160,454,362 |
| `crypto.weak-randomness` | 13 | $3,792,571,470 |
| `infra.supply-chain` | 32 | $2,316,630,000 |
| `logic.bad-debt` | 5 | $1,651,600,000 |
| `bridge.validator-compromise` | 5 | $1,107,600,000 |
| `access.role-bypass` | 32 | $773,340,897 |
| `oracle.spot-reserve-manipulation` | 94 | $653,320,302 |
| `access.delegatecall-injection` | 9 | $643,322,004 |
| `crypto.merkle-forgery` | 7 | $571,060,000 |
| `infra.multisig-compromise` | 7 | $465,900,000 |
| `logic.precision-rounding` | 31 | $441,346,000 |
| `bridge.mint-authorization` | 8 | $414,880,000 |
| `flashloan.governance` | 6 | $334,800,000 |
| `crypto.zk-verifier-bug` | 74 | $326,390,000 |
| `logic.integer-overflow` | 28 | $305,612,500 |
| `logic.accounting-error` | 95 | $286,495,141 |
| `reentrancy.cei-violation` | 21 | $237,997,700 |
| `logic.liquidation-logic` | 17 | $224,308,000 |
| `access.missing-modifier` | 135 | $212,945,728 |
| `bridge.message-spoofing` | 5 | $208,468,000 |
| `logic.reward-debt-mismatch` | 46 | $189,463,868 |
| `oracle.stale-price` | 20 | $187,158,555 |
| `oracle.cross-market-price` | 9 | $185,670,000 |
| `access.owner-takeover` | 15 | $142,278,600 |
| `logic.unchecked-return` | 14 | $131,884,355 |
| `logic.invariant-broken` | 57 | $126,120,076 |
| `reentrancy.cross-function` | 23 | $123,011,000 |

## By chain

| chain | records | tracked loss |
|---|---:|---:|
| ethereum | 706 | $15,307,420,232 |
| bsc | 241 | $2,957,016,783 |
| off-chain | 120 | $15,668,890,333 |
| solana | 113 | $4,755,387,505 |
| arbitrum | 86 | $428,354,584 |
| other | 79 | $24,530,830,835 |
| bitcoin | 44 | $7,520,223,333 |
| polygon | 43 | $2,845,633,705 |
| base | 41 | $83,041,842 |
| optimism | 33 | $91,605,000 |
| cosmos | 30 | $20,074,260,000 |
| avalanche | 21 | $121,989,423 |
| sui | 14 | $226,500,000 |
| polkadot | 11 | $1,250,000 |
| tron | 11 | $1,569,233,333 |
| fantom | 10 | $85,516,667 |
| scroll | 8 | $3,440,000 |
| aptos | 8 | - |
| zksync | 5 | $7,193,000 |
| starknet | 5 | $22,670,000 |
| gnosis | 4 | $47,340,000 |
| blast | 3 | $68,775,000 |
| linea | 3 | $13,720,000 |
| near | 2 | $19,690,000 |
| mantle | 1 | $7,200,000 |

## Coverage by year

| year | records |
|---|---:|
| 2010 | 1 |
| 2013 | 1 |
| 2014 | 2 |
| 2016 | 2 |
| 2017 | 6 |
| 2018 | 19 |
| 2019 | 16 |
| 2020 | 30 |
| 2021 | 101 |
| 2022 | 211 |
| 2023 | 346 |
| 2024 | 233 |
| 2025 | 316 |
| 2026 | 151 |

## Thin classes (fewer than 3 records)

`access.tx-origin`, `solana.cpi-signer`, `move.capability-leak`, `move.resource-abuse`, `substrate.weight-fee`

## Most expensive single records

| loss | date | id | class |
|---:|---|---|---|
| $40,000,000,000 | 2022-05-09 | `evm-2022-05-terra-ust-luna-mint-redeem-reflexivity` | `logic.self-reference` |
| $8,000,000,000 | 2022-11-02 | `offchain-2022-11-ftx-alameda-customer-funds` | `logic.self-reference` |
| $8,000,000,000 | 2022-11-08 | `off-chain-2022-11-ftx-insolvency` | `design.incentive-mismatch` |
| $6,430,000,000 | 2026-10-29 | `evm-2026-10-binance-eip7702-hot-wallet-sweep` | `infra.key-compromise` |
| $4,700,000,000 | 2022-06-12 | `offchain-2022-06-celsius-yield-liquidity-crisis` | `design.liquidity-crisis` |
| $3,500,000,000 | 2020-12-20 | `btc-2020-12-lubian-weak-rng-keys` | `crypto.weak-randomness` |
| $3,500,000,000 | 2022-07-01 | `offchain-2022-07-three-arrows-capital-leverage-collapse` | `design.liquidity-crisis` |
| $2,000,000,000 | 2019-06-27 | `other-2019-06-plustoken-ponzi-collapse` | `design.incentive-mismatch` |
| $2,000,000,000 | 2021-06-16 | `evm-2021-06-iron-finance-titan-partial-collateral` | `design.liquidity-crisis` |
| $1,460,000,000 | 2025-02-21 | `evm-2025-02-bybit-safe-wallet-frontend-compromise` | `infra.supply-chain` |
| $1,000,000,000 | 2022-11-10 | `offchain-2022-11-blockfi-ftx-counterparty-exposure` | `logic.bad-debt` |
| $650,000,000 | 2022-07-05 | `offchain-2022-07-voyager-3ac-receivable-baddebt` | `logic.bad-debt` |
| $624,000,000 | 2022-03-23 | `evm-2022-03-ronin-validator-keys-social-engineered` | `bridge.validator-compromise` |
| $611,000,000 | 2021-08 | `evm-2021-08-poly-network-selector-injection` | `access.delegatecall-injection` |
| $611,000,000 | 2021-08-10 | `evm-2021-08-polynetwork-crosschain-keeper-takeover` | `access.role-bypass` |
| $570,000,000 | 2022-10-06 | `eth-2022-10-bnb-bridge-iavl-empty-proof` | `crypto.merkle-forgery` |
| $534,000,000 | 2018-01-26 | `offchain-2018-01-coincheck-nem-hot-wallet` | `infra.key-compromise` |
| $450,000,000 | 2014-02-24 | `btc-2014-02-mtgox-malleability-coldwallet-theft` | `infra.key-compromise` |
| $387,500,000 | 2026-09-24 | `evm-2026-09-bitget-forged-wallet-commands` | `infra.supply-chain` |
| $326,000,000 | 2022-02-02 | `solana-2022-02-wormhole-instructions-sysvar-spoof` | `bridge.mint-authorization` |
| $320,000,000 | 2026-09-06 | `other-2026-09-liquid-rangeproof-cache-collision` | `crypto.zk-verifier-bug` |
| $305,000,000 | 2024-05-31 | `btc-2024-05-dmm-bitcoin-ginco-wallet-key` | `infra.key-compromise` |
| $290,000,000 | 2024-02-09 | `evm-2024-02-playdapp-mint-key` | `infra.key-compromise` |
| $290,000,000 | 2026-04-18 | `evm-2026-04-kelpdao-single-verifier-spoof` | `bridge.validator-compromise` |
| $285,000,000 | 2025-04-01 | `evm-2025-04-drift-admin-proxy-upgrade` | `infra.key-compromise` |
