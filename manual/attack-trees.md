# Attack trees — 20 classes, traversable top-down

Read this as a decision procedure, not prose. Each tree maps **precondition → capability →
cheapest way to buy that capability → code shape → invariant broken → check that fixes it**.
The order matters: you cannot have a finding until you can name the capability *and* pay for
it, and most "critical" candidates die at step 3 (the capability costs more than the take).

## How to traverse this file against unfamiliar code

1. **Classify the value mover.** Find the one function that moves assets out. Everything else
   is setup. Write down which state variable authorises it.
2. **Enter the tree at the capability you have, not the class name.** The attacker in the
   target code is unprivileged, same-block, and has a flashloan. Start at trees whose
   "capability" is *gas and a callback*, not *a role*.
3. **Price the capability.** If the cheapest route to the capability costs more than the
   extracted value, the finding is Medium at best, and usually QA. Do the arithmetic in the
   report — triagers redo it.
4. **Find the invariant.** If you cannot write the broken assertion as one line of code, you
   do not yet understand the bug.
5. **Check the fix exists and holds.** "Use a TWAP" is not a fix if the TWAP window is shorter
   than the pool can be held for. State the parameter.
6. **Then check the false-positive filter.** Each tree ends with the reason a similar-looking
   candidate is *not* a bug. Use it on your own candidate before writing it up.

Tree numbering below is stable; `corpus.py brief <class>` prints the same skeleton plus corpus
precedents.

---

## 1. `access.missing-modifier`

- **Precondition:** a state-changing function that moves value or changes trust (owner, fee
  recipient, implementation, signer set) and is reachable by any `msg.sender`.
- **Capability:** one external call. No capital.
- **Cheapest route:** read the whole ABI for functions with no modifier, then sort by
  "changes something another function trusts". Look at `initialize`, setters, `setImplementation`,
  `withdraw`, `sweep`, `rescueToken`, `execute`, and every `external` function whose name is a
  noun.
- **Code shape:** the modifier exists but is attached to the wrong function, or the guard is
  `if (msg.sender != owner) revert` inside a function that is `internal` and called from an
  `external` wrapper without the check; or the check is on `tx.origin`.
```solidity
function setFeeRecipient(address r) external { feeRecipient = r; }        // no onlyOwner
function initialize(address o) external { owner = o; }                    // no initializer guard
modifier onlyOwner() { require(tx.origin == owner); _; }                  // phishable
```
- **Invariant broken:** `∀ f ∈ valueMovers: caller(f) ∈ authorised(f)`.
- **Fix that holds:** `onlyOwner`/`onlyRole` on the function itself (not the caller's wrapper),
  `initializer` on every `initialize`, `tx.origin` never in an auth check.
- **False-positive filter:** the function is genuinely permissionless by design (a keeper
  `harvest` with no caller-chosen value) — then only the *arguments* matter.

## 2. `oracle.spot-reserve-manipulation`

- **Precondition:** a value transfer (borrow, mint, liquidate, redeem) priced from pool
  reserves, an LP's `balanceOf`, or a ratio read in the same block.
- **Capability:** enough capital to move that pool by `Δp` and hold it for one block.
- **Cheapest route:** flashloan → swap in the pricing pool → act → swap back. Cost = flash fee
  + swap fee + price impact, and the impact is recovered on unwind. If a *donation*
  (`transfer` to the pool/vault) moves the price, the cost is the donation, which may be
  returned in the same tx.
- **Code shape:** `price = reserve1 * 1e18 / reserve0`, `getReserves()`, `slot0()`,
  `balanceOf(pool)`, `2 * reserve / totalSupply`, or `IERC20(token).balanceOf(strategy)`.
```solidity
(uint112 r0, uint112 r1,) = pair.getReserves();
uint256 price = uint256(r1) * 1e18 / r0;         // spot: one swap moves it
uint256 credit = collateral * price / 1e18;
```
- **Invariant broken:** `borrowLimit(t) == borrowLimit(t+1)` when no protocol state changed —
  i.e. `d(credit)/d(single swap) == 0`.
- **Fix that holds:** price from a source the caller cannot move (aggregator with deviation
  bounds), or a TWAP whose window exceeds the cost-to-hold; plus a per-block
  `maxBorrowIncrease`.
- **False-positive filter:** the pool is deep enough that moving it by the required `Δp` costs
  more than the credit unlocked — show that number and drop the candidate.

## 3. `oracle.twap-window`

- **Precondition:** the protocol uses a TWAP but the window is shorter than the time an
  attacker can profitably hold a distortion (usually because it is one block or a few blocks).
- **Capability:** capital to hold the pool at the distorted price for `W` seconds, paying
  borrow cost + fees, or a pool with a single LP who can be the manipulator.
- **Cheapest route:** borrow the base asset, buy through the pool at block `n`, keep the price
  distorted through `n+W`, act at `n+W`, sell back. Cost ≈ `principal × rate × W/365d` + fees.
  Cheaper still: be the only LP (add liquidity, self-deal the price, remove).
- **Code shape:** `observe([window])` with `window` = 1–3 blocks; `cumulativePrice` divided by
  `elapsed` where `elapsed` can be 1; a `pool.consult(token, amountIn)` with a hardcoded
  10-minute period on a pool with $200k of liquidity.
```solidity
uint32[] memory secs = new uint32[](2); secs[0] = 0; secs[1] = 60;   // 60s window
(uint256[] memory cum, ) = pair.observe(secs);
uint256 twap = (cum[1] - cum[0]) / 60;
```
- **Invariant broken:** `|twap - truePrice| <= ε` for any single actor's capital within `W`.
- **Fix that holds:** `W >= (costToHold) / (edge)` derived from pool depth, not a constant;
  plus a second independent source and a `min/max` band.
- **False-positive filter:** the TWAP spans a period during which the attacker would pay
  funding/borrow cost exceeding the profit — then it is a design note about thin pools.

## 4. `oracle.stale-price`

- **Precondition:** a price consumer that reads the latest answer without checking its
  timestamp/round, or a fallback that silently substitutes an old value.
- **Capability:** wait for a feed gap (often free), or force a gap (L2 sequencer downtime).
- **Cheapest route:** monitor `updatedAt`; act in the first block where the true price has
  moved but `answer` has not. On L2, transact inside the post-downtime grace window.
- **Code shape:** `(, int256 answer,,,) = feed.latestRoundData();` — the tuple's 4th and 5th
  elements dropped; `try feed.latestRoundData() returns (...) { p = a; } catch { p = lastPrice; }`.
```solidity
(, int256 answer, , , ) = priceFeed.latestRoundData();
return uint256(answer) * 1e10;         // no updatedAt, no answeredInRound, no min/max
```
- **Invariant broken:** the price used for value transfer is fresh by the *feed's own*
  heartbeat: `now - updatedAt <= heartbeat`.
- **Fix that holds:** `require(answeredInRound >= roundId && now - updatedAt <= heartbeat)`,
  per-feed heartbeat constants, plus `sequencerUptimeFeed` with a grace period on L2.
- **False-positive filter:** a stale read whose *only* effect is to revert (no value moves) is
  a liveness note, not a severity.

## 5. `logic.share-price-manipulation`

- **Precondition:** shares priced as `totalAssets / totalSupply` where `totalAssets` includes
  a raw `balanceOf`, or an exchange rate recomputed from balances, and no dead shares/virtual
  offset.
- **Capability:** be the first (or a very early) depositor; hold a donation `D >= V`.
- **Cheapest route:** deposit 1 wei → donate `D` directly to the vault/strategy → victim
  deposits `V` → victim's shares `= floor(S * V / (D + V)) = 0` → attacker redeems `D + V`.
  Cost = `D` at risk for one block; profit = `V` minus conversion fees.
- **Code shape:**
```solidity
function totalAssets() public view returns (uint256) {
    return token.balanceOf(address(this));                 // donation is a price move
}
shares = assets * totalSupply / totalAssets();              // when totalSupply == 1
```
- **Invariant broken:** `redeem(deposit(V)) <= V` for all `V`, and
  `convertToAssets(1) >= 1`.
- **Fix that holds:** virtual shares/assets offset (`+10**offset` in both numerator and
  denominator) *or* mint dead shares to `address(0)` on first deposit *and* keep `balanceOf`
  out of `totalAssets` (account for donations explicitly).
- **False-positive filter:** deposits are gated to a keeper that seeds liquidity atomically in
  the deployment tx — then it is QA, and say why.

## 6. `logic.accounting-error`

- **Precondition:** two counters that must move together (debt vs cash, shares vs assets,
  rewards vs index) and any path that moves one.
- **Capability:** one call to the path that desynchronises them; often just a normal user
  action.
- **Cheapest route:** for each writer of counter A, check whether counter B is written on the
  same path. The cheapest desync is usually the *exception* path (partial repay, liquidate,
  pause/unpause, migrate) — normal paths are tested.
- **Code shape:** an `if` branch that `return`s early after a transfer; an `update` function
  missing one of three call sites; a migration that copies balances but not `lastUpdate`.
```solidity
function repay(uint256 amt) external {
    require(token.transferFrom(msg.sender, address(this), amt));
    totalBorrows -= amt;                       // borrowBalance[user] never decreased
    if (amt == balanceOf(msg.sender)) return;  // early return skips the interest snapshot
}
```
- **Invariant broken:** `f(A) == B` for the pair, at every block, not just after the happy path.
- **Fix that holds:** a single `_sync()` that updates both, called at the head of every
  external entry; or derive one counter from the other instead of storing both.
- **False-positive filter:** the desync is transient *within* a function and always repaired
  before any external call — no external observer can see it.

## 7. `logic.precision-rounding`

- **Precondition:** division before multiplication, or a rounding direction that favours the
  user on a path that can be repeated.
- **Capability:** repeat the call many times, or one call where the rounded quantity is a
  payout.
- **Cheapest route:** find `x / a * b` (truncates toward zero and loses `b`), then compute what
  one unit of manipulation is worth. Loop it if the function is cheap; otherwise find the one
  place where `0.9999` rounds to `1`.
- **Code shape:** `shares = assets / pricePerShare` before scaling; `mulDivUp` in a *deposit*
  path; scale factor from `10**decimals` of the wrong token; fee applied after rounding.
```solidity
uint256 out = (amountIn * 1e18 / price) * reserveOut / reserveIn;   // truncation before mul
uint256 fee  = amount * feeBps / 10_000;                            // rounds down, every time
```
- **Invariant broken:** `roundTripValue(x) <= x` for all `x ∈ [1, 1e30]`, and `Σ out <= Σ in + fees`.
- **Fix that holds:** `mulDiv(a, b, c, rounding)` with the direction chosen per direction of
  value flow (round down for user receipts, up for user debts); accumulate the residue.
- **False-positive filter:** the loss is bounded by 1 wei per call and the call costs more
  gas than the gain, with no loop — QA.

## 8. `logic.liquidation-logic`

- **Precondition:** a liquidation path that (a) lets the caller be the violator, (b) does not
  re-check health after seizing, or (c) pays a bonus on collateral the protocol is about to
  mark as bad debt.
- **Capability:** own the position you liquidate, or reach a position whose health is
  momentarily wrong.
- **Cheapest route:** open at max LTV, move the price one tick down (or donate collateral away
  so health dips), self-liquidate, receive `bonus × collateral`, leave the shortfall in the
  pool. Euler's version: donate collateral to reserves so the account is underwater, then
  liquidate it with your own second account.
- **Code shape:** `require(violator != msg.sender)` missing; `seize = repay * bonus / 1e18`
  unbounded by the position's actual collateral; `closeFactor` ignored; health computed on
  `collateral - seized` *after* the transfer out.
```solidity
function liquidate(address v, uint256 repay) external {
    require(isLiquidatable(v));
    token.safeTransferFrom(msg.sender, address(this), repay);
    debt[v] -= repay;
    uint256 seize = repay * (1e18 + bonus) / 1e18;
    collateral[v] -= seize;                      // no clamp to collateral[v]
    token.safeTransfer(msg.sender, seize);       // no post-check of health/bad debt
}
```
- **Invariant broken:** `badDebt_after <= badDebt_before` and `health(u) >= 0` after every
  liquidation that was not preceded by a price change.
- **Fix that holds:** `require(violator != msg.sender)`, clamp `seize` to the position, cap by
  `closeFactor`, recompute health and record bad debt explicitly, and block `donate` from
  reducing `liquidity` without the same check as `withdraw`.
- **False-positive filter:** the protocol's own docs say self-liquidation is permitted *and*
  bad debt is absorbed by a funded reserve with no socialisation — then quantify only the
  reserve drain.

## 9. `logic.collateral-valuation`

- **Precondition:** the value of collateral is derived from something other than an
  independent price: an LP, a share, a wrapper, a CDP debt token, or a second oracle.
- **Capability:** move the derivation by one step (deposit, wrap, donate, repay).
- **Cheapest route:** wrap the collateral in the protocol's own accepted wrapper, then move
  the wrapper's rate (the wrapper is the weakest link, not the asset). Or supply collateral
  whose price is computed from the protocol's own state — self-reference.
- **Code shape:** `value = lp.balanceOf(u) * lpPrice()` where `lpPrice = 2*sqrt(k)` or
  `2*reserve/totalSupply`; `value = shares * vault.pricePerShare()`; the collateral token is
  the protocol's own debt asset.
```solidity
function collateralValue(address u) public view returns (uint256) {
    uint256 lp = lpToken.balanceOf(u);
    return lp * 2 * pair.balanceOf(address(pair)) * price / pair.totalSupply() / 1e18;
}
```
- **Invariant broken:** `collateralValue(u)` cannot change without a price change in the
  underlying asset, from any single actor's action.
- **Fix that holds:** price the *underlying* legs from independent feeds and value the LP as
  `min(2*sqrt(k)*pA*pB, fairValue)`, plus a haircut; reject self-referential collateral.
- **False-positive filter:** the collateral's value can only fall (a staked token's exchange
  rate is monotone) — then only the loss path matters.

## 10. `logic.fee-on-transfer`

- **Precondition:** the protocol credits `amount` from a call argument rather than the actual
  balance delta, and accepts tokens with a transfer fee (or rebasing, or a hook).
- **Capability:** deposit such a token. Zero capital if the token is whitelisted.
- **Cheapest route:** deposit `X` of a fee-on-transfer token: the vault records `X`, holds
  `X - fee`. Repeat until the vault's `totalAssets` overstates custody by enough to withdraw
  more than was deposited (the last withdrawer eats the gap). The exploit version: bridge or
  market where `X - fee` is credited to the *borrower* while `X` is credited as repayment.
- **Code shape:** `token.safeTransferFrom(from, address(this), amount);` then
  `balance[to] += amount;` — no `before/after` measurement.
```solidity
uint256 before = token.balanceOf(address(this));
token.safeTransferFrom(msg.sender, address(this), amount);
uint256 received = token.balanceOf(address(this)) - before;   // or: credit `amount` (bug)
deposits[msg.sender] += received;
```
- **Invariant broken:** `Σ credited == token.balanceOf(this) - unallocated`.
- **Fix that holds:** measure the delta everywhere, or reject non-standard tokens via a
  `transfer` round-trip check at listing time.
- **False-positive filter:** only plain, whitelisted tokens with a known zero fee — then it is
  a documentation note (and becomes a finding again if the whitelist is permissionless).

## 11. `reentrancy.cei-violation`

- **Precondition:** a state update after an external call, where the callee can re-enter a
  function that reads the un-updated state.
- **Capability:** a callback-capable token or a contract receiver (ERC777/677, ERC721/1155
  `onReceived`, ETH `receive`, or a swap callback).
- **Cheapest route:** put the callback in the *first* external call (the `transferFrom` into
  the protocol, not the transfer out — most reviewers only guard the outbound one).
- **Code shape:**
```solidity
function withdraw(uint256 amt) external {
    require(balances[msg.sender] >= amt);
    token.transfer(msg.sender, amt);        // ERC777 hook re-enters here
    balances[msg.sender] -= amt;            // decrement after the call
}
```
- **Invariant broken:** `balances[u] + token.balanceOf(protocol) == constant` across the whole
  tx, including inside callbacks.
- **Fix that holds:** decrement before transfer **and** a `nonReentrant` on every function that
  reads that state (a guard on one of the two is not enough).
- **False-positive filter:** the only accepted token cannot call back (plain ERC20 with no
  hooks) *and* the token list is immutable.

## 12. `reentrancy.read-only`

- **Precondition:** a third contract reads a price/rate from a pool that is mid-operation, and
  that pool's state is inconsistent during a callback (ETH transfer, flash swap, hook).
- **Capability:** trigger the pool's callback while a victim protocol reads it. Usually one
  flashloan + one `remove_liquidity`.
- **Cheapest route:** `flashloan` → `remove_liquidity` on the Curve-style pool to an
  attacker contract whose `receive()` re-enters the *victim* (borrow/withdraw) while
  `get_virtual_price()` is still the pre-burn value → repay. The pool's own `nonReentrant`
  does not protect the victim.
- **Code shape:** the victim's `getPrice()` calls `pool.get_virtual_price()` (or
  `pool.getRate()`, `totalAssets()`, `getReserves()`) with no lock/flag check.
```solidity
function getCollateralPrice() public view returns (uint256) {
    return curvePool.get_virtual_price();            // stale mid-withdraw, no guard
}
```
- **Invariant broken:** `price(victim) == price after pool settles` for every observable block.
- **Fix that holds:** the victim reads `storedRate`/a snapshotted value, calls
  `pool.get_virtual_price()` only after asserting a reentrancy flag of its own, or uses the
  pool's `stored` variants; the pool must update state before transferring ETH.
- **False-positive filter:** no ETH/callback leaves the pool during the read window (pure
  ERC20 pools, or the pool holds a lock that reverts `get_virtual_price`).

## 13. `flashloan.capital-amplification`

- **Precondition:** any check that is proportional to capital rather than to *held* capital —
  collateral, quorum, vote weight, airdrop, rebate tier, or a "balance at time T" snapshot
  taken inside the same tx.
- **Capability:** a flashloan of the relevant asset.
- **Cheapest route:** borrow → satisfy the capital check → extract → repay, all in one tx. The
  cost is only the fee; profitability is `extracted - fee - gas`.
- **Code shape:** `balanceOf(msg.sender)` (not a checkpoint), `totalSupply` for quorum,
  tiered rewards computed from a live balance, "deposit to be eligible" with an immediate
  claim.
```solidity
uint256 bal = stakingToken.balanceOf(msg.sender);
if (bal >= TIER_1) reward = bal * rate;      // live balance, no time dimension
```
- **Invariant broken:** no value transfer can depend on a balance that was acquired and
  released in the same tx.
- **Fix that holds:** checkpoints (`getPriorBalance(account, block.number - 1)`), a minimum
  holding duration, or lock-on-deposit; and cap the per-tx value change.
- **False-positive filter:** the asset cannot be flashloaned (no lending market, permissioned
  token) *and* cannot be borrowed elsewhere — rare, but check before assuming.

## 14. `flashloan.governance`

- **Precondition:** voting power is derived from a live balance or an instantly-credited
  deposit, and a proposal can be created, voted, and executed within the borrowing window.
- **Capability:** flashloan ≥ quorum of the governance token, plus a proposal that pays out.
- **Cheapest route:** borrow token → delegate/self-delegate → `propose` (or vote an existing
  proposal) → vote → `execute` if the delay is 0 or the timelock can be bypassed → repay.
  Beanstalk compressed all of this into one tx because Stalk was credited on deposit.
- **Code shape:** `propose()` requires only `balanceOf(msg.sender) >= threshold`; `VotingDelay
  == 0`; `execute()` callable immediately after `vote` when the quorum is met; `getVotes()`
  reads current balance.
```solidity
function getVotes(address a) public view returns (uint256) { return token.balanceOf(a); }
function propose(...) external returns (uint256) { require(getVotes(msg.sender) >= T); ... }
```
- **Invariant broken:** `votesUsed <= votesHeldAcrossTheVotingPeriod` (a time-weighted
  quantity, not an instantaneous one).
- **Fix that holds:** `getPriorVotes(account, block.number - 1)`, `VotingDelay >= 1 day` for
  fund-moving proposals, a timelock with a delay ≥ the exit window, and excluding
  `updateDelay`/`upgradeTo` selectors from proposals.
- **False-positive filter:** the governor's token is non-transferable or non-borrowable and the
  snapshot is historical — then only check for mint-based supply expansion.

## 15. `bridge.message-spoofing`

- **Precondition:** the destination accepts a message without a proof that ties it to a
  source-chain event — a default root, a zero address, an uninitialised guardian set, or a
  verifier that trusts caller-supplied data.
- **Capability:** craft a message and call `process`/`execute`/`receiveMessage`.
- **Cheapest route:** find the "default" value the verifier treats as valid (`bytes32(0)` root,
  `address(0)` guard, empty guardian array) and construct a message that hits it. Nomad: the
  `initialize` set `acceptableRoot[0x00] = true`, so any message whose `root` was 0 executed.
- **Code shape:**
```solidity
function process(bytes memory message) external {
    bytes32 root = message.root();
    require(acceptableRoot[root]);              // 0x00 is acceptable after initialize()
    (bool ok,) = message.recipient().call(message.body());
}
```
- **Invariant broken:** `∀ executed m: ∃ sourceEvent(m) ∧ isTrusted(root(m), m.time)`.
- **Fix that holds:** explicit `root != bytes32(0)`, initialise the trusted set to the *current*
  root (never the zero value), and require the root to be posted by quorum at a height `<=
  finalised`.
- **False-positive filter:** the destination only accepts messages from a single relayer whose
  signature is checked against a set that is not attacker-writable — that is a trust model, not
  a spoof.

## 16. `bridge.message-replay`

- **Precondition:** a message identifier that omits a field that changes its effect (chain id,
  recipient, amount, nonce), or a consumed-flag written after the effect.
- **Capability:** one valid message; replay it, or mutate a field that is not hashed.
- **Cheapest route:** submit the same message twice (if `consumed` is missing), submit it on a
  second chain with the same nonce (if chain id is not hashed), or change the recipient if the
  id hashes only `(nonce, amount)`.
- **Code shape:** `bytes32 id = keccak256(abi.encode(nonce, amount));` then
  `require(!processed[id]); ... transfer(recipient, amount); processed[id] = true;`
```solidity
bytes32 id = keccak256(abi.encode(msg.nonce, msg.amount));      // no chainId, no recipient
if (processed[id]) revert();
token.transfer(msg.recipient, msg.amount);                       // recipient not in id
processed[id] = true;                                            // written last
```
- **Invariant broken:** `executions(messageId) <= 1`, with `messageId` a function of every
  field the execution reads.
- **Fix that holds:** hash all fields including both chain ids; set the flag before the call;
  namespace per (bridge, chain, version).
- **False-positive filter:** the id hashes the full serialized message and the flag is set
  first — then only check cross-chain/cross-version reuse.

## 17. `crypto.merkle-forgery`

- **Precondition:** proof verification that does not recompute the leaf from the (key, value)
  pair it is about to trust, or that accepts an empty proof/zero-length path as valid for any
  root.
- **Capability:** craft a proof. Cheap: O(depth) hashes.
- **Cheapest route:** find the leaf-hash convention, then build a sibling chain that folds to
  the published root for an arbitrary leaf — possible when the verifier takes `leaf` and
  `path` from calldata and only checks `H(path) == root`, or when the leaf is not
  length-prefixed (second-preimage by concatenation).
- **Code shape:**
```solidity
function verify(bytes32 root, bytes32 leaf, bytes32[] proof) internal pure returns (bool) {
    for (uint i; i < proof.length; ++i)
        leaf = leaf < proof[i] ? keccak256(abi.encodePacked(leaf, proof[i]))
                               : keccak256(abi.encodePacked(proof[i], leaf));
    return leaf == root;                         // leaf never bound to `value`
}
```
- **Invariant broken:** `verify(root, key, value, proof) ⇒ (key, value) ∈ tree(root)`.
- **Fix that holds:** recompute `leaf = H(0x00 || key || value)` with fixed-width encoding,
  bind the path index to the key bits, reject empty proofs, and use a library that hashes
  key-value pairs (not bare leaves).
- **False-positive filter:** the tree is built and consumed in the same contract with no
  external key/value input — then there is nothing to forge.

## 18. `crypto.sig-verification-skip`

- **Precondition:** verification that can be satisfied without a real signature: omitted
  `require(recovered != address(0))`, a sysvar/instruction account the caller supplies, a
  `try/catch` that treats failure as success, or an empty-signature early return.
- **Capability:** craft the input the verifier reads. Often just calldata.
- **Cheapest route:** pass an account/instruction that the verifier reads instead of the real
  sysvar (Solana `load_instruction_at` on a caller-owned account), or exploit
  `ecrecover` returning `address(0)` for a malformed signature so `owner == 0` passes when
  the owner slot is uninitialised.
- **Code shape:**
```solidity
function verify(bytes32 h, uint8 v, bytes32 r, bytes32 s) internal pure returns (address) {
    return ecrecover(h, v, r, s);            // returns address(0) on failure — caller must check
}
// Solana
let ix = load_instruction_at(0, &instruction_sysvar)?;   // account trusted, not the sysvar id
```
- **Invariant broken:** `verified(x) ⇒ ∃ signer ∈ authorisedSet: signerSigned(x)`.
- **Fix that holds:** `require(signer != address(0) && isAuthorised(signer))`; on Solana assert
  `instructions_sysvar.key == sysvar::instructions::id()` and check the instruction index and
  program id; never `try { verify } catch { return true }`.
- **False-positive filter:** recovery is followed by an authorised-set membership check on a
  non-zero address in the same function — then verify the *set* cannot be empty.

## 19. `solana.account-confusion`

- **Precondition:** an instruction takes multiple accounts of the same type without checking
  that each is the account it should be (owner program, PDA seeds, mint, authority).
- **Capability:** supply accounts you control in the wrong slot.
- **Cheapest route:** pass your own token account where the program expects the protocol
  vault; pass a look-alike program-owned account; or supply the pool account from a *different*
  pool that you created. The program reads `amount` from it and credits you.
- **Code shape:**
```rust
// no seeds / owner / mint constraints, only `AccountInfo`
pub fn deposit(ctx: Context<Deposit>, amount: u64) -> Result<()> {
    let vault = &ctx.accounts.vault;              // TokenAccount unchecked
    let data = TokenAccount::unpack(&vault.data.borrow())?;
    // credits `data.amount` to the depositor — attacker supplied their own account
}
```
- **Invariant broken:** every account's `(owner, key, mint, authority)` equals the expected
  tuple before any read of its balance.
- **Fix that holds:** Anchor constraints (`token::mint`, `token::authority`, `seeds`, `bumps`,
  `has_one`) or manual `if account.owner != expected_program { return Err(...) }` plus PDA
  derivation checks, for *every* account that is read.
- **False-positive filter:** the account is only used as a read-only reference whose address
  is checked downstream before the value is used.

## 20. `infra.key-compromise`

- **Precondition:** a single key (or a threshold that is effectively single) authorises
  unbounded value movement, and that key is reachable by an external actor.
- **Capability:** one leaked key, or a signature that bypasses the threshold.
- **Cheapest route:** leak via a dependency/log/front-end, recover from a weak vanity address,
  phish a signer, or compromise a relayer's RPC — then sign one withdrawal. Cost is
  operational, not on-chain.
- **Code shape:** `onlyOwner` on `withdrawAll`, a 1-of-N multisig where N includes a
  compromised EOA, a `mint` reachable by a deployer key still in the set, or an upgrade
  admin that is an EOA.
```solidity
function emergencyWithdraw(uint256 amt) external onlyOwner { token.transfer(owner, amt); }
```
- **Invariant broken:** no single key can move value beyond a bounded, timelocked amount:
  `valueMovedByOneKey <= cap ∧ delay >= exitWindow`.
- **Fix that holds:** timelock + threshold + a rate limit on value movement, keys in HSMs,
  a monitored "break-glass" path that is itself multisig'd.
- **False-positive filter:** the key is a documented admin with a timelock long enough for
  users to exit — then it is a trust assumption, not a vulnerability.

---

## Appendix — the next 12 classes, one line each

Use when the primary trees come back empty; these are lower-loss but high-frequency.

| Class | One-line traversal |
|---|---|
| `logic.missing-slippage` | user-facing swap/deposit with `minOut == 0` or no deadline; the "finding" is the protocol-supplied default, not the user's omission |
| `mev.sandwich` | protocol performs a swap on behalf of users without a bound → searcher extracts; report only if the protocol (not the user) chose the price |
| `mev.liquidation-frontrun` | liquidation bonus paid to the first caller with no Dutch auction → keepers race users to the bonus; severity is the systematic value transfer |
| `access.owner-takeover` | `transferOwnership` to `address(0)`/attacker, `renounceOwnership` then re-init, or a two-step transfer without the accept step |
| `logic.integer-overflow` | unchecked block on a subtraction of user-controllable amounts, or `int256` cast of a uint above `2**255` |
| `crypto.weak-randomness` | `blockhash`/`prevrandao`/`timestamp`/`gasleft()` in a payout decision; grind by reverting |
| `dos.griefing` | a loop over a user-growable array, a `transfer` to a contract that reverts, or a dust-deposit that blocks a `<`/`>` comparison |
| `design.incentive-mismatch` | a reward that can be farmed faster than it accrues (JIT staking, recursive leverage, seigniorage) — quantify the steady-state drain |
| `move.capability-leak` | a `Capability`/`Witness` stored in a shared resource or passed to a public function without a `friend`/`public(friend)` boundary |
| `access.signature-replay` | `permit`/`meta-tx` without `chainId`, `nonce`, or `verifyingContract` in the digest |
| `logic.reward-debt-mismatch` | `rewardDebt` updated on deposit but not on transfer/withdraw → double harvest |
| `solana.missing-signer` | an authority field read from `AccountInfo` without `is_signer`, so any account can act as the admin |

For per-class precedents, `attack_steps`, and detection greps, run
`python3 out/tools/corpus.py brief <class-id>`.

Sources: https://github.com/transmissions11/solcurity ; https://github.com/crytic/building-secure-contracts ; https://swcregistry.io/ ; https://github.com/coral-xyz/sealevel-attacks ; https://secureum.substack.com/
