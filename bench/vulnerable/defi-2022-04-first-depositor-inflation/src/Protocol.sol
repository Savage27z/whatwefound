// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public token;
    uint256 public totalShares;
    mapping(address => uint256) public shares;

    constructor(address _token) {
        token = IERC20(_token);
    }

    function deposit(uint256 assets) external returns (uint256 s) {
        uint256 supply = totalShares;
        uint256 assetsBefore = token.balanceOf(address(this));
        token.transferFrom(msg.sender, address(this), assets);
        if (supply == 0) {
            s = assets;
        } else {
            s = (assets * supply) / assetsBefore;
        }
        shares[msg.sender] += s;
        totalShares += s;
    }

    function redeem(uint256 s) external returns (uint256 assets) {
        assets = (s * token.balanceOf(address(this))) / totalShares;
        shares[msg.sender] -= s;
        totalShares -= s;
        token.transfer(msg.sender, assets);
    }
}
