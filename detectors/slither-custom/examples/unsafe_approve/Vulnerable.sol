// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
}

/// RED: unlimited allowance to a spender the caller picks.
contract ApproverRed {
    IERC20 public immutable token;

    constructor(IERC20 t) {
        token = t;
    }

    function approveFor(address spender) external {
        token.approve(spender, type(uint256).max);
    }
}
