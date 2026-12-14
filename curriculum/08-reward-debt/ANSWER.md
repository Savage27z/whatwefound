# Answer — Exercise 08

**`restake()` credits `(rewardPerShare − initialRewardPerShare[staker]) × balance`, and a brand-new holder starts with `initialRewardPerShare = 0` — so a fresh contract that receives shares by transfer can restake a phantom reward and compound its stake ~2.96% per round, 361 rounds deep.**

## Ground truth

|  |  |
|---|---|
| DeFiHackLabs PoC | `src/test/2026-11/ChainGames_exp.sol` |
| Fork | Polygon, block `97338783` |
| Exploit tx | `0x3705970a2eb947041640522d36d34822fc6a0eed3d0a9f05fff986da273019b4` |
| Verdict in this curriculum | PASS |

## Root cause

`ValidatorShare.restake()` reinvests accrued liquid rewards into new shares as `(rewardPerShare - initialRewardPerShare[msg.sender]) * balanceOf(msg.sender)`. `initialRewardPerShare` is set when a holder *buys a voucher* — but not when shares arrive by ordinary ERC-20 transfer. A freshly deployed contract that receives shares keeps `initialRewardPerShare = 0` while the validator already carries a large accrued `rewardPerShare`, so `restake()` mints it a reward backed by no new stake. Routing the whole balance through a new contract each round compounds the balance at a fixed rate with no cap, and the inflated shares are then sold into an unbond that `StakeManager.transferFunds` pays out of the shared pool of nine delegators.

**The wrong guard / variable, named precisely.** The wrong variable is `initialRewardPerShare[recipient]`: it is never initialised to the current `rewardPerShare` on transfer. The missing hook is the ERC-20 `_beforeTokenTransfer`/`_afterTokenTransfer` (or an equivalent checkpoint in `restake`) that would settle and re-base both sides of a share transfer.

## Call sequence

1. Buy ~1,000 CHAIN with USDC on the real Uniswap V3 pool and `buyVoucher` on validator 13.
2. Deploy a fresh contract; transfer the whole share balance into it. The contract's `initialRewardPerShare` is 0 while the validator's `rewardPerShare` is already large.
3. Call `restake()` from the fresh contract: it is credited `(rewardPerShare − 0) × balance` of shares for free.
4. Send the balance to *another* fresh contract and repeat — each round compounds at ≈2.96%, with no cap and no cost.
5. After 361 rounds the 1,000 CHAIN of real stake has become 37,071,944 shares.
6. `sellVoucher()` into a legacy unbond, wait out the one-second withdrawal delay, and `unstakeClaimTokens()`; `StakeManager.transferFunds` pays the full amount out of the pool.

## Why the existing guard misses it

The reward maths is correct for the (index_at_buy, index_now) interval the design assumes every holder has. Transfers break that assumption: the recipient has no interval, and the contract treats 'no interval' as 'entitled to everything accrued since deployment'. The claim path does enforce its own checks (shares > 0, matured unbond) — they simply operate on shares that were manufactured.

## Fix (minimal, in the protocol's own style)

Settle and re-base the reward index on every share transfer, and cap `restake` by the reward actually funded since the holder's last checkpoint.

```diff
 function _beforeTokenTransfer(address from, address to, uint256 amount) internal override {
+    if (from != address(0) && to != address(0)) {
+        // settle the sender's pending rewards before it loses the balance
+        _settleReward(from);
+        // the recipient inherits the *current* index, not zero
+        initialRewardPerShare[to] = rewardPerShare;
+    }
 }
// and in restake()
+    uint256 pending = _pendingReward(msg.sender);
+    require(pending <= validatorRewardPool - claimedRewards, "unfunded reward");
```

## Invariant that would have caught it

> `sum over all holders of (rewardPerShare − initialRewardPerShare[h]) * balance[h] <= rewards funded since the last checkpoint`, and for every transfer, `balance[h] * indexPerShare` is conserved between sender and recipient.

Expressed as a test, that invariant fails on block `97338783` and passes on the fixed code.

## Verified run on this machine

`forge test --contracts src/test/2026-11/ChainGames_exp.sol` on this machine: `[PASS] testExploit()` and `[PASS] testControl_noInflationNoClaim()` (2 tests, 255s). Logs: `CHAIN bought on DEX: 382,427.1…` (notional spent), `recycle rounds: 361`, `inflated shares: 37,071,944.236267557655673590`, `CHAIN drained: 36,007,148.334503496028863428`, `pool CHAIN after: 1,933,142.721411532033050459`.

## Common wrong answers and what they miss

- **"Price manipulation of the CHAIN/USDC pool"** — The pool is used honestly to buy 1,000 CHAIN; the profit comes from minted shares, not from a price.
- **"Missing access control on restake"** — `restake` is meant to be permissionless; the problem is what it credits.
- **"Reentrancy in unstakeClaimTokens"** — No callback occurs; the claim path is correct and pays what it is told to pay.
