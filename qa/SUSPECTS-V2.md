# Suspects v2 — cannot prove wrong, but do not trust

These are records where something does not add up but where I could not fetch a source that *states* the correct value, or where the sources contradict each other. Nothing here has been edited. Each entry names the specific test that would settle it.

Ordering is by expected value of resolving it, not by severity of the doubt.

---

## A. Replay does not reproduce the incident the record describes

### A1 `launchpad-2025-03-four-meme-migration-sandwich` — the record splices two different incidents

- `date` 2025-03-18, `loss_usd` 120,000, `replay.path` `src/test/2025-02/FourMeme_exp.sol`.
- SlowMist's alert for the March incident is dated 2025-03-18 and Decrypt reports "205 BNB was then split and moved across four wallets" ≈ $119k at that day's price — so the **date and loss are consistent, and the 120,000 should not be changed** (CertiK's $200k and PeckShield's 183k describe the *February* incident, and DeFiLlama carries 80k for the March one).
- But the **replay path points at the February PoC** (`2025-02` directory), which forks a different block and demonstrates the February mechanism. The record's title says "second migration attack", matching March.
- **Test:** run `forge test --match-path src/test/2025-02/FourMeme_exp.sol` and compare its fork block and attack tx against the March 18 attack tx. If they differ, `replay` belongs on a separate February record and this one should be `available: false`.

### A2 `dhl-20250812-bebop-jamsettlement-arbitrary-interactions` — `replay.path` holds two paths

- Value is `src/test/2025-08/Bebop_dex_exp.sol and src/test/2025-08/BaseBebopSettlement_exp.sol`. Both files exist; the field is a sentence, not a path.
- A consumer that opens `replay.path` will fail on the string. Also this record duplicates `evm-2025-08-bebop-jamorder-arbitrary-interaction-transferfrom` (see report §1.6, cluster 9) and the two disagree on value (21,000 vs 24,875.46).
- **Test:** run both PoCs, sum the USD-denominated headers, and decide whether the pair should be one record with two replay entries or two records.

### A3 The 137 non-DeFiHackLabs `replay.path` values

- Several are prose, not paths: `BIP-50 post-mortem`, `BIP-141 / BIP-62 history`, `03-transactions.md, 05-onchain.md`, `TUSD token / issuer redemption`, `contracts/universal/`, `math (cosmossdk.io/math)`, `substrate/frame`.
- **Test:** resolve each against the `replay.repo` it names; anything that is not a path in that repo should become `replay.available: false` with the prose moved to `replay.notes`.

---

## B. Loss figure contradicted by DeFiLlama but corroborated by the record's own PoC

### B1 `2025-09-13-kame-aggregation-router-arbitrary-executor-call` — 18,168 vs 1,300,000

- The DeFiHackLabs header reads `Total Lost : 18167.880000 USD`, and Sei explorer pages show `+17,999.88 ($17,997.29)` received by the attacker. DeFiLlama records "Kame Aggregator" on 2025-09-12 at **$1.3M**.
- 72× apart. Two secondary sources support the corpus; one primary aggregator disagrees by a factor that looks like it might be counting the router's whole TVL rather than the drained amount.
- **Test:** enumerate every token transfer out of the Kame router in the attack transaction and price them at that block; whichever figure that sum lands on is the answer. Archive RPC on Sei (chain id 1329) is required.

### B2 `solana-2025-11-upbit-hot-wallet-signature-infra` — 36,000,000, cited to `api.llama.fi` alone

- The only reference is the /hacks JSON endpoint. No article, no on-chain pointer.
- **Test:** pull the DeFiLlama entry for this incident and confirm 36M; independently confirm against Upbit's own statement or an on-chain consolidation of the 700k cited in the trace.

---

## C. Duplicate clusters that disagree on the value

Each of these is one event recorded twice with different numbers. The *test* is the same in every case — go to the primary post-mortem and read the settlement paragraph — and the *risk* is that whichever copy is edited later will drift further.

| Event | Values in the corpus | Test |
|---|---|---|
| Gala Games 2024-05 | 21,800,000 / 216,000,000 | Already resolved: 216M is 5B GALA at face value, 21.8M is what was dumped. DeFiLlama says 22.3M. Corrected in `corrections-v2.jsonl`; the duplicate still needs merging. |
| Tornado Cash 2023-05 | 1,000,000 / 2,700,000 | Which figure does the on-chain trace of the attacker's withdrawal support? The governance takeover itself moved no funds; the loss is the value extracted through the malicious proposal. |
| KyberSwap Elastic 2023-11 | 47,500,000 / 48,000,000 / 48,800,000 | BlockSec's write-up says "losses in excess of $48M"; three records should not carry three numbers. |
| zkLend 2025-02 | 9,500,000 / 9,600,000 | zkLend's own post-mortem states a single value; both records should use it. |
| Inverse Finance 2022-04 | 15,000,000 / 15,600,000 | The 15.6M figure is the one usually attributed to the April INV manipulation. |
| Bebop 2025-08 | 21,000 / 24,875.46 | Sum of the two PoC headers is 24,875.46; the 21,000 record appears to omit the Base leg. |

---

## D. Figures that differ from a source by less than the sources disagree among themselves

Correcting any of these would be my judgement rather than a source statement, so I left them.

| Record | Corpus | Source says | Why I did not correct |
|---|---|---|---|
| `btc-2014-02-mtgox-malleability-coldwallet-theft` | 450,000,000 | Wikipedia: "$473 million near the time of the filing"; a cited NYT headline: "$480 Million Bitcoin Loss" | 450M is the figure in general use; the two citations contradict each other by more than the corpus differs from either. |
| `cdp-2024-03-prisma-migrate-trove-zap` | 11,600,000 | LlamaRisk post-mortem: "3,479.24 ETH, or approximately $12 million" | 3% apart, and 3,257 ETH ≈ $11M appears earlier in the same document. An "$12m" summary and an "$11m" transfer figure in one source is not a basis for correction. |
| `evm-2024-06-bazaar-permission-check` | 1,400,000 | DeFiHackLabs header 1.4M; researcher tweet "$1.5M was hacked" | The record follows its replay source; the tweet is a rounded announcement. |
| `agent-2026-05-bankr-wallet-signing-compromise` | 170,000 | Cointelegraph: "as much as $150,000 … from some [wallets]" | Both figures are hedged; the article never states a total. |
| `launchpad-2025-03-four-meme-migration-sandwich` | 120,000 | 80k (DeFiLlama) / 183k (PeckShield) / 200k (CertiK) / 205 BNB (Decrypt) | See A1 — the sources are describing different incidents. |
| `evm-2023-11-mevbot-smartvault-unauth-swap` | 2,000,000 | Researcher tweet: "~$2M" | Confirmed as stated; listed only because the figure is an approximation with a tilde. |

---

## E. Records whose entire evidence base is unreachable or empty

### E1 The 22 records citing only `https://api.llama.fi/hacks`

A JSON endpoint is not a citation: it cannot support a chain, a mechanism, a fork block or an attacker address, and it is a moving target. Examples: `solana-2022-12-ratio-finance-developer-key-collateral-drain`, `sui-2025-10-typus-oracle-update-v2-no-auth`, `solana-2026-01-step-finance-executive-device-keys`, `solana-2026-03-goonfi-amm-pricing-config`.

- **Test:** DeFiLlama records carry a `description` field — check whether it actually describes the mechanism in `root_cause`. Where it does not, the record's `confidence` should not be `high`.

### E2 The 19 records with confirmed-dead references

Listed in the report §1.2. Every one is a non-EVM or infrastructure record whose only substantive citation was a documentation page that has since moved or a Fantom explorer that no longer resolves.

- **Test:** for each, locate the current docs URL for the cited section and re-point. Where the docs page was the *only* support for a code-level claim, downgrade `confidence` until a source is restored.

### E3 The 12 references to X/Twitter that return 404

`x.com` answers 404 to non-browser clients for tweets that exist, so these are neither confirmed dead nor confirmed alive. Every record whose only citation is such a tweet is unverified in this pass.

---

## F. Classification calls I would revisit

### F1 `rwa-2023-11-backed-restricted-token` — `access.role-bypass`

The root cause describes a permissioned ERC-20 with an issuer-controlled allowlist and broker-dealer-only redemption. No bypass and no attacker action is described; `impact_class` claims `freeze` and `loss-of-funds` without a mechanism.

- **Test:** is there a published incident where the allowlist was actually circumvented? If not, this is a design description and belongs as `design.liquidity-crisis` only, with `impact_class: ["freeze"]`.

### F2 `ai-at-055` (MLflow model registry) — `ai.tool-trust`

Mechanism is pickle deserialization of a model artefact, i.e. remote code execution through deserialization. `web.deserialization` is the matching taxonomy id and is not in `secondary_classes`.

- **Test:** read the advisory (CVE for MLflow unsafe deserialization); if the trigger is an uploaded artefact rather than an agent trusting tool output, reclassify primary to `web.deserialization`.

### F3 `ai-sc-070` (TermiX) — `loss_usd: null` while its own source states a figure

The stalkchain trace computes "about 11,045 USDC plus 2.16 WBNB, roughly $11,960" from the chain. The record has `impact_class: ["loss-of-funds","theft"]` and no amount.

- **Test:** confirm the trace's address list against TermiX's December 6 incident report, then set `loss_usd: 11960` with `confidence: medium`.

---

## G. Attribution and chain claims I could not test

- **`evm-2026-04-kelpdao-single-verifier-spoof`** — 290M confirmed by rekt ("Approximately $290 million gone", CertiK ~$290M). But rekt also reports the operative primitive as a 1-of-1 LayerZero verifier, and the corpus classifies it `bridge.validator-compromise`. If the verifier was *spoofed* rather than *compromised*, `bridge.message-spoofing` is the correct primary. **Test:** read the KelpDAO/LayerZero post-mortem for whether the signer key was stolen or the message forged.
- **`evm-2026-09-bitget-forged-wallet-commands`** — 387.5M matches rekt's revised figure, but the article records three successive estimates ($351.6M → $350M → $387.5M). The corpus picked the final revised number; that is defensible but should be pinned to the revision date in `notes`.
- **Multi-chain cases where `chain` lists a chain the loss did not touch.** Several records list 4–6 chains because the protocol deployed there, not because funds moved there (e.g. `evm-2024-04-pike-finance-uninitialized-proxy` lists four chains). **Test:** intersect `chain` with the chains named in the settlement paragraph of the primary post-mortem.
