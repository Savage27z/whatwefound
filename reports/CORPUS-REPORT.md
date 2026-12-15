# Corpus report

- records: **2825** (1151 incidents, 1674 findings)
- tracked losses: **$102,503,103,950**
- replay status: not-applicable 1689, unverified 960, ran 102, compiled 24
- confidence: high 1578, medium 1006, low 191

## Where the money actually went, by attack class

| class | records | tracked loss |
|---|---:|---:|
| `design.incentive-mismatch` | 79 | $50,311,697,138 |
| `infra.key-compromise` | 92 | $11,971,000,000 |
| `design.liquidity-crisis` | 20 | $10,256,000,000 |
| `logic.self-reference` | 8 | $8,008,532,000 |
| `crypto.weak-randomness` | 16 | $3,792,670,470 |
| `access.delegatecall-injection` | 18 | $2,733,002,004 |
| `logic.bad-debt` | 13 | $1,708,000,000 |
| `bridge.validator-compromise` | 14 | $1,621,468,000 |
| `bridge.message-spoofing` | 21 | $1,298,758,000 |
| `logic.integer-overflow` | 35 | $1,212,503,000 |
| `bridge.mint-authorization` | 20 | $1,136,212,000 |
| `access.role-bypass` | 96 | $802,703,619 |
| `logic.precision-rounding` | 63 | $728,526,000 |
| `infra.supply-chain` | 72 | $637,787,000 |
| `oracle.spot-reserve-manipulation` | 107 | $619,358,302 |
| `crypto.merkle-forgery` | 10 | $571,060,000 |
| `infra.multisig-compromise` | 9 | $479,465,800 |
| `oracle.cross-market-price` | 40 | $365,391,000 |
| `logic.accounting-error` | 166 | $337,896,483 |
| `crypto.zk-verifier-bug` | 74 | $326,390,000 |
| `access.upgrade-authorization` | 29 | $322,109,000 |
| `reentrancy.cei-violation` | 28 | $277,345,700 |
| `logic.liquidation-logic` | 32 | $211,308,000 |
| `flashloan.governance` | 10 | $210,050,000 |
| `logic.collateral-valuation` | 34 | $205,620,572 |
| `access.missing-modifier` | 176 | $197,998,287 |
| `oracle.stale-price` | 63 | $189,248,555 |
| `design.auction-failure` | 22 | $165,320,000 |
| `logic.reward-debt-mismatch` | 70 | $163,205,964 |
| `logic.unchecked-return` | 27 | $157,734,355 |

## By chain

| chain | records | tracked loss |
|---|---:|---:|
| ethereum | 1444 | $38,530,902,186 |
| arbitrum | 482 | $556,612,354 |
| bsc | 454 | $3,449,503,787 |
| off-chain | 427 | $15,753,890,333 |
| base | 363 | $200,036,736 |
| polygon | 278 | $3,269,162,439 |
| optimism | 266 | $168,748,857 |
| solana | 210 | $5,236,341,211 |
| other | 204 | $5,239,170,370 |
| avalanche | 120 | $134,895,161 |
| bitcoin | 52 | $7,548,240,000 |
| cosmos | 51 | $20,178,003,500 |
| gnosis | 39 | $47,333,333 |
| sui | 39 | $235,256,179 |
| scroll | 21 | $3,440,000 |
| aptos | 20 | $25,500,000 |
| fantom | 19 | $106,516,667 |
| near | 19 | $25,890,000 |
| starknet | 19 | $32,170,000 |
| linea | 18 | $55,434,286 |
| polkadot | 15 | $2,083,333 |
| tron | 15 | $1,576,208,333 |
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
| 2016 | 8 |
| 2017 | 16 |
| 2018 | 34 |
| 2019 | 42 |
| 2020 | 61 |
| 2021 | 193 |
| 2022 | 369 |
| 2023 | 488 |
| 2024 | 454 |
| 2025 | 513 |
| 2026 | 588 |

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
| $1,460,000,000 | 2025-02-21 | `aa-2025-02-bybit-safe-delegatecall` | `access.delegatecall-injection` |
| $1,000,000,000 | 2022-11-10 | `offchain-2022-11-blockfi-ftx-counterparty-exposure` | `logic.bad-debt` |
| $900,000,000 | 2018-04-22 | `defi-2018-04-bec-batch-overflow` | `logic.integer-overflow` |
| $650,000,000 | 2022-07-05 | `offchain-2022-07-voyager-3ac-receivable-baddebt` | `logic.bad-debt` |
| $624,000,000 | 2022-03-23 | `evm-2022-03-ronin-validator-keys-social-engineered` | `bridge.validator-compromise` |
| $611,000,000 | 2021-08 | `evm-2021-08-poly-network-selector-injection` | `access.delegatecall-injection` |
| $611,000,000 | 2021-08-10 | `bridge-poly-2021-08-manager-executes-keeper-rotation` | `bridge.mint-authorization` |
| $611,000,000 | 2021-08-10 | `defi-2021-08-poly-network-delegatecall-injection` | `access.delegatecall-injection` |
| $611,000,000 | 2021-08-10 | `evm-2021-08-polynetwork-crosschain-keeper-takeover` | `access.role-bypass` |
| $570,000,000 | 2022-10-06 | `bridge-bnb-2022-10-iavl-proof-forgery` | `bridge.message-spoofing` |
| $570,000,000 | 2022-10-06 | `eth-2022-10-bnb-bridge-iavl-empty-proof` | `crypto.merkle-forgery` |
| $534,000,000 | 2018-01-26 | `offchain-2018-01-coincheck-nem-hot-wallet` | `infra.key-compromise` |
| $450,000,000 | 2014-02-24 | `btc-2014-02-mtgox-malleability-coldwallet-theft` | `infra.key-compromise` |
| $387,500,000 | 2026-09-24 | `evm-2026-09-bitget-forged-wallet-commands` | `infra.supply-chain` |
| $326,000,000 | 2022-02-02 | `solana-2022-02-wormhole-instructions-sysvar-spoof` | `bridge.mint-authorization` |
| $320,000,000 | 2026-09-06 | `other-2026-09-liquid-rangeproof-cache-collision` | `crypto.zk-verifier-bug` |
