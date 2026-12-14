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

    constructor(address _asset, address _reward) {
        asset = IERC20(_asset);
        reward = IERC20(_reward);
    }

    function deposit(uint256 amt) external {
        asset.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
    }

    function withdraw(uint256 amt) external {
        balance[msg.sender] -= amt;
        asset.transfer(msg.sender, amt);
    }

    function harvest() external {
        uint256 r = balance[msg.sender]; // 1 reward per asset, instantly
        reward.transfer(msg.sender, r);
    }
}
