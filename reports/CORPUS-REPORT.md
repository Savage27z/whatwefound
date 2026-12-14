# Corpus report

- records: **1903** (959 incidents, 944 findings)
- tracked losses: **$99,542,953,280**
- replay status: not-applicable 1147, unverified 685, ran 71
- confidence: high 1075, medium 687, low 141

## Where the money actually went, by attack class

| class | records | tracked loss |
|---|---:|---:|
| `logic.self-reference` | 7 | $48,008,532,000 |
| `infra.key-compromise` | 72 | $11,478,280,000 |
| `design.liquidity-crisis` | 12 | $10,200,000,000 |
| `design.incentive-mismatch` | 32 | $10,161,019,362 |
| `crypto.weak-randomness` | 13 | $3,792,571,470 |
| `infra.supply-chain` | 32 | $2,316,630,000 |
| `bridge.validator-compromise` | 15 | $1,721,468,000 |
| `logic.bad-debt` | 6 | $1,651,600,000 |
| `bridge.mint-authorization` | 16 | $1,135,920,000 |
| `bridge.message-spoofing` | 16 | $1,003,908,000 |
| `access.role-bypass` | 44 | $794,045,869 |
| `access.delegatecall-injection` | 8 | $643,322,004 |
| `oracle.spot-reserve-manipulation` | 101 | $630,630,302 |
| `crypto.merkle-forgery` | 8 | $571,060,000 |
| `logic.precision-rounding` | 41 | $492,826,000 |
| `infra.multisig-compromise` | 8 | $465,965,800 |
| `flashloan.governance` | 7 | $334,800,000 |
| `oracle.cross-market-price` | 31 | $332,320,000 |
| `crypto.zk-verifier-bug` | 74 | $326,390,000 |
| `access.upgrade-authorization` | 23 | $322,251,000 |
| `logic.accounting-error` | 110 | $315,970,141 |
| `logic.integer-overflow` | 29 | $305,703,000 |
| `reentrancy.cei-violation` | 21 | $237,545,700 |
| `logic.liquidation-logic` | 24 | $224,308,000 |
| `access.missing-modifier` | 141 | $219,102,587 |
| `oracle.stale-price` | 46 | $188,148,555 |
| `logic.reward-debt-mismatch` | 50 | $162,463,868 |
| `logic.unchecked-return` | 16 | $157,734,355 |
| `reentrancy.cross-function` | 25 | $150,359,259 |
| `access.owner-takeover` | 15 | $142,278,600 |

## By chain

| chain | records | tracked loss |
|---|---:|---:|
| ethereum | 982 | $16,058,627,491 |
| bsc | 370 | $3,577,963,608 |
| arbitrum | 264 | $450,724,417 |
| off-chain | 209 | $15,718,890,333 |
| base | 197 | $89,025,175 |
| polygon | 188 | $3,180,585,705 |
| other | 182 | $25,196,064,418 |
| optimism | 182 | $106,348,333 |
| solana | 176 | $5,236,341,211 |
| avalanche | 77 | $145,938,589 |
| bitcoin | 48 | $7,576,573,333 |
| sui | 37 | $234,341,000 |
| cosmos | 31 | $20,074,260,000 |
| fantom | 19 | $106,516,667 |
| gnosis | 19 | $49,273,333 |
| scroll | 19 | $3,440,000 |
| aptos | 19 | $25,500,000 |
| polkadot | 15 | $2,083,333 |
| linea | 13 | $13,720,000 |
| tron | 12 | $1,571,208,333 |
| zksync | 11 | $7,193,000 |
| blast | 5 | $68,775,000 |
| mantle | 5 | $7,200,000 |
| starknet | 5 | $22,670,000 |
| near | 3 | $19,690,000 |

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
| 2020 | 44 |
| 2021 | 153 |
| 2022 | 307 |
| 2023 | 406 |
| 2024 | 283 |
| 2025 | 339 |
| 2026 | 299 |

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
