# Corpus report

- records: **2065** (974 incidents, 1091 findings)
- tracked losses: **$99,845,748,286**
- replay status: not-applicable 1244, unverified 748, ran 73
- confidence: high 1145, medium 763, low 157

## Where the money actually went, by attack class

| class | records | tracked loss |
|---|---:|---:|
| `logic.self-reference` | 8 | $48,008,532,000 |
| `infra.key-compromise` | 73 | $11,502,430,000 |
| `design.liquidity-crisis` | 12 | $10,200,000,000 |
| `design.incentive-mismatch` | 47 | $10,163,019,362 |
| `crypto.weak-randomness` | 15 | $3,792,571,470 |
| `infra.supply-chain` | 32 | $2,316,630,000 |
| `bridge.validator-compromise` | 15 | $1,721,468,000 |
| `logic.bad-debt` | 8 | $1,656,600,000 |
| `bridge.mint-authorization` | 17 | $1,135,920,000 |
| `bridge.message-spoofing` | 16 | $1,003,908,000 |
| `access.role-bypass` | 47 | $794,045,869 |
| `logic.precision-rounding` | 53 | $678,026,000 |
| `access.delegatecall-injection` | 8 | $643,322,004 |
| `oracle.spot-reserve-manipulation` | 101 | $620,830,302 |
| `crypto.merkle-forgery` | 8 | $571,060,000 |
| `infra.multisig-compromise` | 8 | $465,965,800 |
| `oracle.cross-market-price` | 36 | $346,191,000 |
| `flashloan.governance` | 7 | $334,800,000 |
| `crypto.zk-verifier-bug` | 74 | $326,390,000 |
| `access.upgrade-authorization` | 25 | $322,251,000 |
| `logic.accounting-error` | 134 | $318,870,141 |
| `logic.integer-overflow` | 32 | $312,503,000 |
| `reentrancy.cross-function` | 28 | $262,359,259 |
| `logic.liquidation-logic` | 30 | $224,308,000 |
| `access.missing-modifier` | 143 | $219,102,587 |
| `reentrancy.cei-violation` | 23 | $196,545,700 |
| `oracle.stale-price` | 48 | $188,148,555 |
| `logic.reward-debt-mismatch` | 58 | $162,463,868 |
| `logic.unchecked-return` | 19 | $157,734,355 |
| `access.owner-takeover` | 17 | $142,278,600 |

## By chain

| chain | records | tracked loss |
|---|---:|---:|
| ethereum | 1065 | $16,226,733,751 |
| bsc | 397 | $3,582,163,608 |
| arbitrum | 361 | $532,912,163 |
| base | 242 | $98,785,175 |
| polygon | 213 | $3,189,220,705 |
| off-chain | 210 | $15,718,890,333 |
| optimism | 200 | $117,383,333 |
| other | 194 | $25,214,564,418 |
| solana | 184 | $5,236,341,211 |
| avalanche | 108 | $146,309,589 |
| bitcoin | 48 | $7,576,573,333 |
| sui | 37 | $234,341,000 |
| cosmos | 31 | $20,074,260,000 |
| gnosis | 22 | $49,273,333 |
| fantom | 19 | $106,516,667 |
| scroll | 19 | $3,440,000 |
| aptos | 19 | $25,500,000 |
| polkadot | 15 | $2,083,333 |
| linea | 13 | $13,720,000 |
| tron | 13 | $1,571,208,333 |
| zksync | 11 | $7,193,000 |
| blast | 5 | $68,775,000 |
| mantle | 5 | $7,200,000 |
| starknet | 5 | $22,670,000 |
| near | 3 | $19,690,000 |
| ton | 1 | - |

## Coverage by year

| year | records |
|---|---:|
| 2010 | 1 |
| 2013 | 1 |
| 2014 | 2 |
| 2015 | 2 |
| 2016 | 7 |
| 2017 | 10 |
| 2018 | 24 |
| 2019 | 25 |
| 2020 | 45 |
| 2021 | 153 |
| 2022 | 314 |
| 2023 | 417 |
| 2024 | 295 |
| 2025 | 355 |
| 2026 | 414 |

## Thin classes (fewer than 3 records)

`solana.cpi-signer`, `substrate.weight-fee`, `move.arithmetic`, `move.visibility`, `move.hot-potato`, `move.upgrade-cap`, `web.oauth`, `web.file-upload`, `web.ssti`, `web.mass-assignment`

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
