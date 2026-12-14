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
    address public owner;
    uint256 public accRewardPerShare;
    uint256 public totalStaked;
    mapping(address => uint256) public balance;
    mapping(address => uint256) public rewardDebt;
    mapping(address => uint256) public accrued;

    constructor(address _s, address _r) {
        staking = IERC20(_s);
        reward = IERC20(_r);
        owner = msg.sender;
    }

    function _settle(address who) internal {
        uint256 owed = (balance[who] * accRewardPerShare) / 1e18 - rewardDebt[who];
        accrued[who] += owed;
        rewardDebt[who] = (balance[who] * accRewardPerShare) / 1e18;
    }

    function stake(uint256 amt) external {
        _settle(msg.sender);
        staking.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
        totalStaked += amt;
        rewardDebt[msg.sender] = (balance[msg.sender] * accRewardPerShare) / 1e18;
    }

    function notifyReward(uint256 amt) external {
        require(msg.sender == owner, "not owner");
        reward.transferFrom(msg.sender, address(this), amt);
        if (totalStaked > 0) accRewardPerShare += (amt * 1e18) / totalStaked;
    }

    function claim() external {
        _settle(msg.sender);
        uint256 pending = accrued[msg.sender];
        accrued[msg.sender] = 0;
        reward.transfer(msg.sender, pending);
    }
}
