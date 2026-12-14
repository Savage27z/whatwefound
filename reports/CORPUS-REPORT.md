# Corpus report

- records: **2399** (1054 incidents, 1345 findings)
- tracked losses: **$100,486,228,965**
- replay status: not-applicable 1511, unverified 807, ran 81
- confidence: high 1323, medium 889, low 187

## Where the money actually went, by attack class

| class | records | tracked loss |
|---|---:|---:|
| `design.incentive-mismatch` | 61 | $50,180,619,362 |
| `infra.key-compromise` | 87 | $11,722,430,000 |
| `design.liquidity-crisis` | 20 | $10,256,000,000 |
| `logic.self-reference` | 7 | $8,008,532,000 |
| `crypto.weak-randomness` | 15 | $3,792,571,470 |
| `infra.supply-chain` | 61 | $2,197,242,000 |
| `bridge.validator-compromise` | 15 | $1,721,468,000 |
| `logic.bad-debt` | 13 | $1,708,000,000 |
| `bridge.message-spoofing` | 17 | $1,295,908,000 |
| `bridge.mint-authorization` | 18 | $1,136,212,000 |
| `access.role-bypass` | 74 | $782,445,869 |
| `logic.precision-rounding` | 59 | $719,026,000 |
| `access.delegatecall-injection` | 9 | $643,322,004 |
| `oracle.spot-reserve-manipulation` | 103 | $620,930,302 |
| `crypto.merkle-forgery` | 8 | $571,060,000 |
| `infra.multisig-compromise` | 9 | $479,465,800 |
| `oracle.cross-market-price` | 40 | $365,391,000 |
| `flashloan.governance` | 7 | $334,800,000 |
| `logic.accounting-error` | 145 | $333,385,320 |
| `crypto.zk-verifier-bug` | 74 | $326,390,000 |
| `access.upgrade-authorization` | 27 | $322,251,000 |
| `logic.integer-overflow` | 34 | $312,503,000 |
| `reentrancy.cei-violation` | 24 | $269,545,700 |
| `logic.liquidation-logic` | 33 | $224,308,000 |
| `access.missing-modifier` | 154 | $219,102,587 |
| `logic.collateral-valuation` | 34 | $205,620,572 |
| `oracle.stale-price` | 62 | $188,148,555 |
| `logic.reward-debt-mismatch` | 61 | $162,463,868 |
| `logic.unchecked-return` | 21 | $157,734,355 |
| `reentrancy.cross-function` | 26 | $150,359,259 |

## By chain

| chain | records | tracked loss |
|---|---:|---:|
| ethereum | 1237 | $36,568,133,037 |
| bsc | 416 | $3,587,469,608 |
| arbitrum | 409 | $553,345,449 |
| off-chain | 343 | $15,718,890,333 |
| base | 264 | $196,505,461 |
| polygon | 238 | $3,198,720,705 |
| optimism | 217 | $169,043,619 |
| solana | 202 | $5,236,341,211 |
| other | 199 | $5,256,878,704 |
| avalanche | 118 | $133,809,589 |
| bitcoin | 53 | $7,576,573,333 |
| sui | 39 | $235,256,179 |
| cosmos | 34 | $20,074,263,500 |
| gnosis | 27 | $49,273,333 |
| scroll | 21 | $3,440,000 |
| aptos | 20 | $25,500,000 |
| fantom | 19 | $106,516,667 |
| linea | 18 | $55,434,286 |
| polkadot | 15 | $2,083,333 |
| tron | 15 | $1,571,208,333 |
| zksync | 12 | $7,193,000 |
| mantle | 10 | $49,214,286 |
| blast | 5 | $68,775,000 |
| starknet | 5 | $22,670,000 |
| near | 4 | $19,690,000 |
| ton | 1 | - |

## Coverage by year

| year | records |
|---|---:|
| 2010 | 1 |
| 2013 | 1 |
| 2014 | 4 |
| 2015 | 3 |
| 2016 | 7 |
| 2017 | 16 |
| 2018 | 33 |
| 2019 | 41 |
| 2020 | 58 |
| 2021 | 182 |
| 2022 | 347 |
| 2023 | 477 |
| 2024 | 400 |
| 2025 | 381 |
| 2026 | 448 |

## Thin classes (fewer than 3 records)

`solana.cpi-signer`, `substrate.weight-fee`, `move.arithmetic`, `move.visibility`, `move.hot-potato`, `move.upgrade-cap`, `web.file-upload`, `web.mass-assignment`, `mev.time-bandit`

## Most expensive single records

| loss | date | id | class |
|---:|---|---|---|
| $40,000,000,000 | 2022-05-09 | `stable-2022-05-terra-ust-reflexive-collapse` | `design.incentive-mismatch` |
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
| $611,000,000 | 2021-08-10 | `bridge-poly-2021-08-manager-executes-keeper-rotation` | `bridge.mint-authorization` |
| $611,000,000 | 2021-08-10 | `evm-2021-08-polynetwork-crosschain-keeper-takeover` | `access.role-bypass` |
| $570,000,000 | 2022-10-06 | `bridge-bnb-2022-10-iavl-proof-forgery` | `bridge.message-spoofing` |
| $570,000,000 | 2022-10-06 | `eth-2022-10-bnb-bridge-iavl-empty-proof` | `crypto.merkle-forgery` |
| $534,000,000 | 2018-01-26 | `offchain-2018-01-coincheck-nem-hot-wallet` | `infra.key-compromise` |
| $450,000,000 | 2014-02-24 | `btc-2014-02-mtgox-malleability-coldwallet-theft` | `infra.key-compromise` |
| $387,500,000 | 2026-09-24 | `evm-2026-09-bitget-forged-wallet-commands` | `infra.supply-chain` |
| $326,000,000 | 2022-02-02 | `solana-2022-02-wormhole-instructions-sysvar-spoof` | `bridge.mint-authorization` |
| $320,000,000 | 2026-09-06 | `other-2026-09-liquid-rangeproof-cache-collision` | `crypto.zk-verifier-bug` |
| $305,000,000 | 2024-05-31 | `btc-2024-05-dmm-bitcoin-ginco-wallet-key` | `infra.key-compromise` |
| $295,000,000 | 2026-04-01 | `solana-2026-04-drift-durable-nonce-presigned-admin-takeover` | `access.upgrade-authorization` |
