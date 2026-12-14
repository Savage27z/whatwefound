// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Synthetix-style staking rewards over a funded pool, RED variant: `updatePool`
/// accumulates reward-per-share without dividing by the total staked, so the pool
/// promises far more than it holds.
contract RewardsRed {
    uint256 public constant REWARD_PER_SECOND = 1e15;
    uint256 public constant PRECISION = 1e18;

    uint256 public immutable periodEnd;
    uint256 public lastUpdate;
    uint256 public accPerShare;
    uint256 public totalStaked;
    uint256 public poolBalance;

    mapping(address => uint256) public staked;
    mapping(address => uint256) public rewardDebt;
    address[3] public actors;

    constructor() {
        periodEnd = block.timestamp + 1000;
        lastUpdate = block.timestamp;
        poolBalance = 1e18; // exactly the rewards emitted over the period
        actors[0] = address(0x10000);
        actors[1] = address(0x20000);
        actors[2] = address(0x30000);
    }

    function stake(uint256 amount) external {
        updatePool();
        uint256 a = amount % 1e21;
        staked[msg.sender] += a;
        totalStaked += a;
        rewardDebt[msg.sender] = (staked[msg.sender] * accPerShare) / PRECISION;
    }

    function unstake(uint256 amount) external {
        updatePool();
        uint256 a = amount % (staked[msg.sender] + 1);
        staked[msg.sender] -= a;
        totalStaked -= a;
        rewardDebt[msg.sender] = (staked[msg.sender] * accPerShare) / PRECISION;
    }

    function updatePool() public {
        if (block.timestamp <= lastUpdate) return;
        uint256 end = block.timestamp < periodEnd ? block.timestamp : periodEnd;
        uint256 dt = end - lastUpdate;
        lastUpdate = block.timestamp;
        if (dt == 0 || totalStaked == 0) return;
        // RED: missing `* PRECISION / totalStaked`
        accPerShare += REWARD_PER_SECOND * dt;
    }

    function pending(address who) public view returns (uint256) {
        uint256 acc = accPerShare;
        if (block.timestamp > lastUpdate && totalStaked > 0) {
            uint256 end = block.timestamp < periodEnd ? block.timestamp : periodEnd;
            uint256 dt = end > lastUpdate ? end - lastUpdate : 0;
            acc += REWARD_PER_SECOND * dt;
        }
        return (staked[who] * acc) / PRECISION > rewardDebt[who]
            ? (staked[who] * acc) / PRECISION - rewardDebt[who]
            : 0;
    }

    function echidna_rewards_fully_backed() public view returns (bool) {
        uint256 owed;
        for (uint256 i = 0; i < actors.length; i++) {
            owed += pending(actors[i]);
        }
        return owed <= poolBalance;
    }
}
