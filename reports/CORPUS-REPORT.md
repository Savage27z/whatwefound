# Corpus report

- records: **2657** (1125 incidents, 1532 findings)
- tracked losses: **$101,316,711,950**
- replay status: not-applicable 1648, unverified 899, ran 86, compiled 24
- confidence: high 1502, medium 963, low 192

## Where the money actually went, by attack class

| class | records | tracked loss |
|---|---:|---:|
| `design.incentive-mismatch` | 69 | $50,311,697,138 |
| `infra.key-compromise` | 92 | $13,418,100,000 |
| `design.liquidity-crisis` | 20 | $10,256,000,000 |
| `logic.self-reference` | 7 | $8,008,532,000 |
| `crypto.weak-randomness` | 16 | $3,792,670,470 |
| `logic.bad-debt` | 13 | $1,708,000,000 |
| `bridge.validator-compromise` | 14 | $1,621,468,000 |
| `bridge.message-spoofing` | 20 | $1,298,758,000 |
| `bridge.mint-authorization` | 20 | $1,136,212,000 |
| `access.role-bypass` | 89 | $1,004,703,619 |
| `infra.supply-chain` | 72 | $737,617,000 |
| `logic.precision-rounding` | 62 | $728,526,000 |
| `access.delegatecall-injection` | 11 | $643,322,004 |
| `oracle.spot-reserve-manipulation` | 106 | $635,458,302 |
| `crypto.merkle-forgery` | 9 | $571,060,000 |
| `infra.multisig-compromise` | 9 | $479,465,800 |
| `oracle.cross-market-price` | 40 | $365,391,000 |
| `logic.accounting-error` | 158 | $337,896,483 |
| `flashloan.governance` | 10 | $334,800,000 |
| `crypto.zk-verifier-bug` | 74 | $326,390,000 |
| `access.upgrade-authorization` | 29 | $322,109,000 |
| `logic.integer-overflow` | 35 | $312,503,000 |
| `reentrancy.cei-violation` | 28 | $277,345,700 |
| `logic.liquidation-logic` | 33 | $224,308,000 |
| `access.missing-modifier` | 175 | $219,857,287 |
| `logic.collateral-valuation` | 34 | $205,620,572 |
| `oracle.stale-price` | 63 | $189,248,555 |
| `design.auction-failure` | 21 | $165,320,000 |
| `logic.reward-debt-mismatch` | 69 | $163,205,964 |
| `logic.unchecked-return` | 26 | $157,734,355 |

## By chain

| chain | records | tracked loss |
|---|---:|---:|
| ethereum | 1338 | $37,201,217,948 |
| bsc | 427 | $3,587,951,549 |
| off-chain | 426 | $15,718,890,333 |
| arbitrum | 417 | $554,745,449 |
| base | 281 | $198,292,831 |
| polygon | 241 | $3,269,001,868 |
| optimism | 218 | $169,043,619 |
| solana | 203 | $5,236,341,211 |
| other | 200 | $5,258,303,704 |
| avalanche | 118 | $133,809,589 |
| bitcoin | 53 | $7,576,573,333 |
| cosmos | 51 | $20,178,003,500 |
| sui | 39 | $235,256,179 |
| gnosis | 29 | $49,273,333 |
| scroll | 21 | $3,440,000 |
| aptos | 20 | $25,500,000 |
| fantom | 19 | $106,516,667 |
| near | 19 | $25,890,000 |
| starknet | 19 | $32,170,000 |
| linea | 18 | $55,434,286 |
| polkadot | 15 | $2,083,333 |
| tron | 15 | $1,571,208,333 |
| ton | 15 | $2,582,600 |
| zksync | 12 | $7,193,000 |
| mantle | 10 | $49,214,286 |
| blast | 5 | $68,775,000 |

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
| 2021 | 189 |
| 2022 | 363 |
| 2023 | 486 |
| 2024 | 435 |
| 2025 | 475 |
| 2026 | 545 |

## Thin classes (fewer than 3 records)

`solana.cpi-signer`, `substrate.weight-fee`, `move.arithmetic`, `move.visibility`, `move.hot-potato`, `move.upgrade-cap`, `web.mass-assignment`, `mev.time-bandit`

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
| $1,460,000,000 | 2025-02-21 | `web-2025-02-bybit-safe-frontend-delegatecall` | `infra.key-compromise` |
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
