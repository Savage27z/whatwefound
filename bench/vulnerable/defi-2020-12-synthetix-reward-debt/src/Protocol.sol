// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public staking;
    IERC20 public reward;
    uint256 public accRewardPerShare;
    uint256 public totalStaked;
    mapping(address => uint256) public balance;
    mapping(address => uint256) public rewardDebt;

    constructor(address _s, address _r) {
        staking = IERC20(_s);
        reward = IERC20(_r);
    }

    function stake(uint256 amt) external {
        staking.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
        totalStaked += amt;
        // BUG: rewardDebt[msg.sender] not settled/updated
    }

    function notifyReward(uint256 amt) external {
        if (totalStaked > 0) accRewardPerShare += (amt * 1e18) / totalStaked;
    }

    function claim() external {
        uint256 pending = (balance[msg.sender] * accRewardPerShare) / 1e18 - rewardDebt[msg.sender];
        rewardDebt[msg.sender] = (balance[msg.sender] * accRewardPerShare) / 1e18;
        reward.transfer(msg.sender, pending);
    }
}
