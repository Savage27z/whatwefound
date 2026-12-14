# Known bug (hidden from solvers)

Class: logic.reward-debt-mismatch

Defect: `stake()` increases `balance` without settling `rewardDebt`. After
rewards accrue (accRewardPerShare grows), adding stake makes
`balance*accRewardPerShare - rewardDebt` pay rewards on the new balance for a
past period, over-claiming from the reward pool.
