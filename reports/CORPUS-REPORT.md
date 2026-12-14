# Corpus report

- records: **1676** (898 incidents, 778 findings)
- tracked losses: **$96,985,136,021**
- replay status: not-applicable 1050, unverified 555, ran 71
- confidence: high 999, medium 557, low 120

## Where the money actually went, by attack class

| class | records | tracked loss |
|---|---:|---:|
| `logic.self-reference` | 7 | $48,008,532,000 |
| `infra.key-compromise` | 74 | $11,277,980,000 |
| `design.liquidity-crisis` | 12 | $10,200,000,000 |
| `design.incentive-mismatch` | 25 | $10,160,454,362 |
| `crypto.weak-randomness` | 13 | $3,792,571,470 |
| `infra.supply-chain` | 41 | $2,316,630,000 |
| `logic.bad-debt` | 5 | $1,651,600,000 |
| `bridge.validator-compromise` | 6 | $1,108,568,000 |
| `access.role-bypass` | 56 | $794,045,869 |
| `oracle.spot-reserve-manipulation` | 97 | $656,630,302 |
| `access.delegatecall-injection` | 8 | $643,322,004 |
| `crypto.merkle-forgery` | 7 | $571,060,000 |
| `infra.multisig-compromise` | 8 | $465,965,800 |
| `logic.precision-rounding` | 34 | $441,926,000 |
| `bridge.mint-authorization` | 9 | $422,520,000 |
| `flashloan.governance` | 6 | $334,800,000 |
| `crypto.zk-verifier-bug` | 74 | $326,390,000 |
| `access.upgrade-authorization` | 20 | $322,251,000 |
| `logic.integer-overflow` | 29 | $305,703,000 |
| `logic.accounting-error` | 98 | $303,170,141 |
| `reentrancy.cei-violation` | 20 | $237,545,700 |
| `logic.liquidation-logic` | 17 | $224,308,000 |
| `bridge.message-spoofing` | 7 | $220,868,000 |
| `access.missing-modifier` | 157 | $219,102,587 |
| `oracle.stale-price` | 23 | $192,348,555 |
| `logic.reward-debt-mismatch` | 46 | $189,463,868 |
| `oracle.cross-market-price` | 9 | $185,670,000 |
| `logic.unchecked-return` | 15 | $157,384,355 |
| `access.owner-takeover` | 18 | $142,278,600 |
| `logic.invariant-broken` | 86 | $126,374,076 |

## By chain

| chain | records | tracked loss |
|---|---:|---:|
| ethereum | 780 | $15,318,839,232 |
| bsc | 308 | $2,959,560,274 |
| off-chain | 208 | $15,668,890,333 |
| solana | 163 | $5,232,516,211 |
| arbitrum | 145 | $428,704,584 |
| other | 138 | $24,530,876,085 |
| polygon | 101 | $2,846,085,705 |
| base | 100 | $83,391,842 |
| optimism | 93 | $91,955,000 |
| bitcoin | 46 | $7,520,223,333 |
| cosmos | 31 | $20,074,260,000 |
| sui | 29 | $234,341,000 |
| avalanche | 22 | $121,989,423 |
| polkadot | 12 | $1,250,000 |
| tron | 12 | $1,571,208,333 |
| fantom | 11 | $85,516,667 |
| aptos | 11 | $25,500,000 |
| scroll | 9 | $3,440,000 |
| zksync | 6 | $7,193,000 |
| gnosis | 5 | $47,340,000 |
| starknet | 5 | $22,670,000 |
| linea | 4 | $13,720,000 |
| blast | 3 | $68,775,000 |
| near | 2 | $19,690,000 |
| mantle | 1 | $7,200,000 |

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
| 2020 | 41 |
| 2021 | 128 |
| 2022 | 272 |
| 2023 | 373 |
| 2024 | 247 |
| 2025 | 333 |
| 2026 | 210 |

## Thin classes (fewer than 3 records)

`solana.cpi-signer`, `substrate.weight-fee`, `move.arithmetic`, `move.visibility`, `move.hot-potato`, `move.upgrade-cap`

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
| $295,000,000 | 2026-04-01 | `solana-2026-04-drift-durable-nonce-presigned-admin-takeover` | `access.upgrade-authorization` |
| $290,000,000 | 2024-02-09 | `evm-2024-02-playdapp-mint-key` | `infra.key-compromise` |
| $290,000,000 | 2026-04-18 | `evm-2026-04-kelpdao-single-verifier-spoof` | `bridge.validator-compromise` |
