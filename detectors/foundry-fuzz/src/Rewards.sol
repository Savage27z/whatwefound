// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Synthetix-style staking rewards drawn from a pre-funded pool.
abstract contract RewardsBase {
    uint256 public constant REWARD_PER_SECOND = 1e15;
    uint256 public constant PRECISION = 1e18;

    uint256 public immutable periodEnd;
    uint256 public lastUpdate;
    uint256 public accPerShare;
    uint256 public totalStaked;
    uint256 public poolBalance = 1e18;

    mapping(address => uint256) public staked;
    mapping(address => uint256) public rewardDebt;
    address[3] public actors = [address(0x10000), address(0x20000), address(0x30000)];

    constructor() {
        periodEnd = block.timestamp + 1000;
        lastUpdate = block.timestamp;
    }

    function _accrue() internal virtual;

    function stake(uint256 amount) public {
        _accrue();
        uint256 a = amount % 1e21;
        staked[msg.sender] += a;
        totalStaked += a;
        rewardDebt[msg.sender] = (staked[msg.sender] * accPerShare) / PRECISION;
    }

    function unstake(uint256 amount) public {
        _accrue();
        uint256 a = amount % (staked[msg.sender] + 1);
        staked[msg.sender] -= a;
        totalStaked -= a;
        rewardDebt[msg.sender] = (staked[msg.sender] * accPerShare) / PRECISION;
    }

    function pendingAt(address who, uint256 acc) public view returns (uint256) {
        uint256 gross = (staked[who] * acc) / PRECISION;
        return gross > rewardDebt[who] ? gross - rewardDebt[who] : 0;
    }

    function currentAcc() public view returns (uint256) {
        return accPerShare;
    }

    function totalOwed() public view returns (uint256) {
        uint256 acc = currentAcc();
        uint256 owed;
        for (uint256 i = 0; i < actors.length; i++) {
            owed += pendingAt(actors[i], acc);
        }
        return owed;
    }
}

contract RewardsRed is RewardsBase {
    /// RED: reward-per-share missing the /totalStaked scaling.
    function _accrue() internal override {
        if (block.timestamp <= lastUpdate) return;
        uint256 end = block.timestamp < periodEnd ? block.timestamp : periodEnd;
        uint256 dt = end > lastUpdate ? end - lastUpdate : 0;
        lastUpdate = block.timestamp;
        if (dt == 0 || totalStaked == 0) return;
        accPerShare += REWARD_PER_SECOND * dt;
    }
}

contract RewardsGreen is RewardsBase {
    /// GREEN: scaled by PRECISION/totalStaked.
    function _accrue() internal override {
        if (block.timestamp <= lastUpdate) return;
        uint256 end = block.timestamp < periodEnd ? block.timestamp : periodEnd;
        uint256 dt = end > lastUpdate ? end - lastUpdate : 0;
        lastUpdate = block.timestamp;
        if (dt == 0 || totalStaked == 0) return;
        accPerShare += (REWARD_PER_SECOND * dt * PRECISION) / totalStaked;
    }
}
