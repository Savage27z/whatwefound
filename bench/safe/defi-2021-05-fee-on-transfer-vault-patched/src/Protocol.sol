// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

interface IFeeToken {
    function transferFrom(address f, address t, uint256 a) external returns (bool);
    function balanceOf(address w) external view returns (uint256);
}

contract Protocol {
    IFeeToken public token;
    uint256 public totalAssets;
    mapping(address => uint256) public shares;

    constructor(address _token) {
        token = IFeeToken(_token);
    }

    function deposit(uint256 amt) external {
        uint256 before = token.balanceOf(address(this));
        token.transferFrom(msg.sender, address(this), amt);
        uint256 received = token.balanceOf(address(this)) - before;
        totalAssets += received;
        shares[msg.sender] += received;
    }
}
