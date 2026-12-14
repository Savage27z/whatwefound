// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public asset;
    IERC20 public reward;
    mapping(address => uint256) public balance;
    mapping(address => uint256) public lastDeposit;

    constructor(address _asset, address _reward) {
        asset = IERC20(_asset);
        reward = IERC20(_reward);
    }

    function deposit(uint256 amt) external {
        asset.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
        lastDeposit[msg.sender] = block.timestamp;
    }

    function withdraw(uint256 amt) external {
        balance[msg.sender] -= amt;
        asset.transfer(msg.sender, amt);
    }

    function harvest() external {
        require(block.timestamp >= lastDeposit[msg.sender] + 1 days, "lock not elapsed");
        uint256 r = balance[msg.sender];
        lastDeposit[msg.sender] = block.timestamp;
        reward.transfer(msg.sender, r);
    }
}
