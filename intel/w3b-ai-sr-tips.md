# @W3B_AI_SR (0xki) — bug bounty tips, distilled

Source: [x.com/W3B_AI_SR](https://x.com/W3B_AI_SR) — Web3/AI security researcher, HackenProof hunter, ~8.7k posts.
Harvest window: posts recoverable without an X login — 318 full-text posts pulled from the public profile render plus search indexes of his status pages (Nov–Dec 2026), out of ~8,700 total. Everything below is his framing, quoted or tightly paraphrased, with the original post linked. Coverage caveat at the bottom.

---

## 1. Where the money actually is

**Self-hosted programs are the arbitrage.** A large share of his feed is programs that pay but sit outside Immunefi/HackerOne/Code4rena, so far fewer eyes see them: AladdinDAO ($500K crit), UMA ($1M), Across ($1M), Curve ($250K), Convex ($250K), Safe Foundation ($1M), Kraken/Ink ($1.5M), OKX ($1M), Relay, Splits, Squads, Phoenix, Tori, Resupply, Curvance, Merkl, Nomad-style email-only programs. His recurring point: *if you have to email a report to a docs page instead of clicking "submit", most hunters never look.*

- "$500 to $100k, set by a published severity x likelihood table. Off any platform, so it's easy to miss." — [Relay Protocol](https://x.com/W3B_AI_SR/status/2120463408789139497)
- "Across Protocol's bug bounty runs by email, not on a platform, so few hunters look at it. Critical up to $1M… scope includes off-chain code like the relayer bots." — [Across](https://x.com/W3B_AI_SR/status/2120478599736103128)
- "Splits has a self-hosted bug bounty most hunters miss: up to $50k for crits." — [Splits](https://x.com/W3B_AI_SR/status/2121264484563984711)

**Hunt the youngest code in the scope.** His standing heuristic is to go at the newest, least-reviewed component rather than the flagship contract everyone has read:

- "bnbagent-sdk is in scope next to bsc, reth and tss-lib. Agent SDKs are young code that signs transactions. Fewer eyes than bsc." — [BNB Chain](https://x.com/W3B_AI_SR/status/2125283807456608602)
- "The one I'd copy for dApp backends: GraphQL introspection on, plus a password reset mutation that only wanted a userId. Check wallet-linked APIs." — [cyber-ninjaaa $20K write-up](https://x.com/W3B_AI_SR/status/2127757608270610892)

**Agent/AI surface is where the payout growth is.** MCP servers, agent wallets and LLM products now carry critical-tier bounties (Meta Muse $300K, Apple PCC $1M, Google AI VRP, 0DIN, Amazon VRP, Proton Lumo, multiple MCP programs at $10K–$25K). His framing: an agent that signs transactions is a new attack surface, and it is under-audited.

- "If you shipped an MCP server, attack it before someone else does… Equixly found command injection in 43% of the MCP servers they tested. The class I'd check first: does what the human approves match what actually runs?" — [MCP checklist](https://x.com/W3B_AI_SR/status/2125359210254794917)

## 2. Read the payout mechanics before you write a line of PoC

- **Uniswap's formula**: "Impact is 60%, likelihood 25%, PoC maturity 10%, report quality only 5%." — [Uniswap](https://x.com/W3B_AI_SR/status/2121152268313428059). Implication: a mature PoC moves the number more than prose.
- **Percentage-of-funds caps** are the norm on self-hosted programs: 10% of funds at risk (Morpheus, Stake DAO, Rigoblock, Bounce, OnRe with a floor), 20% of funds (Metric), 10% of contract value (Ethos). A "critical" on a small pool pays small.
- **Testnet-only findings drop a tier** — "prove it on mainnet code" (Pacifica). Same for admin-key-only bugs, which several programs exclude outright (UMA: "Admin-key bugs are out of scope, so hunt what anyone can call").
- **Burns, deposits and KYC reduce the expected value**: 1 SOL burn per report (Firedancer), 20 USDC burn (Phoenix), $20 deposit (Cantina/Ondo), refundable 15 USDC (gage), KYC on several.
- **No-medium programs exist.** "this program has no payout for medium severities. They finally after 3 MONTHS decided not to pay!" — [Bluefin](https://x.com/W3B_AI_SR/status/2117308816991674546). Stake DAO: "No Medium or Low."
- **Terms move under you.** "That reward section has changed 3 times in that 6 months… now they have removed medium that was definitely there." — [fee refund post](https://x.com/W3B_AI_SR/status/2118347733215887618). Practical tip: snapshot the reward table on the day you submit.

## 3. Where to start inside a scope

His "where I'd start" calls are the most reusable part of the feed:

- **Settlement and withdrawals, not UI** — "I'd skip the UI and go straight at settlement and withdrawals" (Ondo Perps).
- **Mint authority** — "I'd start with who can mint" (Monolith stablecoin factory).
- **Oracle dispute flow** — "Start with the oracle dispute flow" (UMA).
- **Mint/redeem/cross-chain paths** — Paxos Transit: "Mint, redeem and cross-chain paths are where I would start."
- **On-chain NAV/mint/redeem math** when off-chain capital is out of scope (OnRe).
- **Mint/burn parity for BTC-backed assets** — "For BTC onchain, mint and burn have to match reality" (Lombard).
- **Key share and consensus logic** in distributed validators (Obol).
- **Vote-market / liquid lockers** for governance-adjacent protocols (Stake DAO).
- **Cross-chain trust boundaries**: "Cross-chain designs add trust boundaries. Map them against the scope." (Aerodrome/Sherlock)
- **Read the known-issues list first.** Project 0: "Known-issues list is long. Read it first" — the fastest way to avoid a dupe.

## 4. Technical lessons he actually posts (the transferable bug classes)

- **A valid signature is not a safe transaction.** "Chainflip paid out on a signature that matched the live key but carried an out-of-sequence nonce. The check passed. The vault still emptied. Verifying who signed is not enough. Something has to check what is being signed (nonce, amount, destination, policy)." — [post](https://x.com/W3B_AI_SR/status/2124680487960502556)
- **Token hooks can drain a pool mid-transfer.** "TENDRIL's sell hook cut the pair's balance and synced reserves before the rest of the sell landed… Never sync reserves mid-transfer." — [post](https://x.com/W3B_AI_SR/status/2118359764803477748)
- **Header injection still pays in wallet flows.** "Two bytes, `\r\n`, paid $8,200… I'd test the same on wallet sign-in redirects. If login writes your input into headers, the signature check won't save you." — [post](https://x.com/W3B_AI_SR/status/2125707666563670204)
- **What you see is not what you sign.** "One third-party script. 178 sites. Crypto wallet addresses swapped right in the browser… Check the address on your wallet's screen, not the page." — [Optimizely supply-chain post](https://x.com/W3B_AI_SR/status/2123111745149346251)
- **Scope misconfiguration is a bug class.** "Loopscale says a pricing misconfiguration let 1 kySOL back a 4,597 SOL loan." Ask whether audit scope covers oracle and asset config, not just `.sol` files. — [post](https://x.com/W3B_AI_SR/status/2118711759142101108)
- **Agent guardrails must be independent of the model.** "Don't fight the model. Find where the check and the action disagree." (huntr Lockdown) — [post](https://x.com/W3B_AI_SR/status/2123203881182081161); "An agent that can read your .env can leak it… set permissions before prompts" — [post](https://x.com/W3B_AI_SR/status/2126226016171606077)
- **Scoped keys over full keys.** "Your agent doesn't need your whole key. It needs a scoped key with limits, checked before every signature." — [post](https://x.com/W3B_AI_SR/status/2125528167679238538)
- **Upgrade hatches are a risk surface.** "A hatch is a key that can be lost or phished. Ask if the contract needs one. If yes: timelock, multisig, exit window." — [post](https://x.com/W3B_AI_SR/status/2127021759371124837)
- **Meta's Muse top payouts** (worth studying as patterns): $300K for trusting a local proxy header that a second proxy layer made forgeable; $90K for prompt injection via a fake tool status page. — [post](https://x.com/W3B_AI_SR/status/2118305962519875734)
- **Arbitrary call = arbitrary loss.** "NFTStrategy lost 366 Chimpers, 37 Quirkies and 15 Sweeps. `buyTargetNFT()` let anyone make it call any contract, so it listed its NFTs on Seaport at 1 wei. No signature: it was `msg.sender`." — [post](https://x.com/W3B_AI_SR/status/2129607548638523826). Pattern: a function that takes a target and calldata, with no allow-list and no approval check.
- **"Owned by address(0)" is not "owned by nobody".** Hydration lost ~1,421 ETH (~$2.23M) through its Frontier EVM layer; his audit check: who can upgrade *and* what limiter stands behind withdrawals. — [post](https://x.com/W3B_AI_SR/status/2131089463530950706)
- **Check both sides of a swap and zero the allowance.** K3's sBOLD vault lost $3.43M: "`swap()` checked BOLD came back, not that collateral left, and kept the router approval." — [post](https://x.com/W3B_AI_SR/status/2127762389605011469)
- **When supply jumps, don't stop at the ERC-20.** 138M APE minted ($9.89M) was a "chain-level yield issue" — check yield and balance accounting, not just the token contract. — [post](https://x.com/W3B_AI_SR/status/2128920269339431275)
- **On-chain IDOR.** "Does the function trust a user or id argument, or check `msg.sender` owns it? Missing ownership checks are just onchain IDORs." — [post](https://x.com/W3B_AI_SR/status/2127777992604598740)
- **Audit an agent by its map, not by prompt injection first.** input → decision → capability → identity → authorization → action → impact. "The bug is the missing check between capability and action." — [post](https://x.com/W3B_AI_SR/status/2122346201014059141)
- **dApp frontends are JavaScript too.** Check prototype pollution in how query params are merged into config, and CRLF in anything written to headers.
- **Untrusted repo content can steer a coding agent** — a hidden HTML comment in a README that GitHub hides and the agent reads. Rule: an agent reading untrusted repos should not hold tokens.
- **Canary keys work.** Dragos/HD Moore planted fake AWS keys in ~2M AI prompts; the keys were stolen and used. A prompt is not a vault.

## 5. Triage and platform reality (his most repeated theme)

- **Getting to "valid" is the filter.** "Valid means it made it through triage and the team agreed it's real. Plenty of reports never get that far." — [post](https://x.com/W3B_AI_SR/status/2128884165760389415)
- **Slow, silent programs are a real cost.** Bluefin: submitted 30 Jul, validated medium 16 Sep, "no payout for medium" on 2 Nov. Sui/HackenProof: "7 months… 1 is triaged, 5 in review." — [post](https://x.com/W3B_AI_SR/status/2123779814058295362)
- **Watch for programs rewriting the rules to dodge payment.** Paxeer/Sidiora: two GitHub advisories fixed in days, then `SECURITY.md` changed to exclude GitHub reports, still unpaid. — [post](https://x.com/W3B_AI_SR/status/2125560818422956119)
- **Duplicates happen fast; speed matters more than polish on obvious bugs.** "it's a dup. but it was super quick reply." — [post](https://x.com/W3B_AI_SR/status/2125304545433563278)
- **AI-generated spam gets programs to reject everything.** Stake DAO: "AI spam gets all your reports rejected." Kraken: "No AI-generated reports."
- **The market is brutal and he says so with numbers**: "curl shut the bounty after 1 in 20 reports was real. GitHub cut public criticals from $30k to $10k… ~95% of HackerOne submitters earn $0; paid hunters avg ~$1,620/yr. Manual still pays if you hunt logic AI cannot." — [post](https://x.com/W3B_AI_SR/status/2118291559724552604)

## 6. Skill advice

- Learn the language before the target: "Solana programs are Rust. Learn the language first, then audit the program. That's the order I'd give a new hunter." — [post](https://x.com/W3B_AI_SR/status/2124813321702609125)
- The scarce skill is reading: "If nobody can read what the agent wrote, nobody can tell what it is about to sign." — [post](https://x.com/W3B_AI_SR/status/2124846677387559096)
- Post-quantum migration code is exploitable *now*: "The risk today isn't a quantum computer. It's the migration code: verifiers, hybrid accounts, key rotation, legacy-key claims." — [pinned](https://x.com/W3B_AI_SR/status/2129926689421688899)

---

## Coverage caveat

X gates profile history behind login, so this is not all 8,700 posts. It is every post recoverable from the public render plus search-engine indexes of his status pages: 318 posts, weighted to Nov–Dec 2026. Nothing here is paraphrased into a claim he did not make; every item links to the post it came from. Structured program data from the same harvest: [`data/programs.jsonl`](../data/programs.jsonl) (95 programs with tiers, submission channel and "where to start" notes).
