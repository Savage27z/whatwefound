// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Protocol-owned reserve pool. Collateral written off by borrowers is
///         parked here and can be released by governance.
contract Reserves {
    address public immutable admin;
    uint256 public balance;

    event Parked(address indexed from, uint256 amount);

    constructor() {
        admin = msg.sender;
    }

    function park(address from, uint256 amount) external {
        balance += amount;
        emit Parked(from, amount);
    }

    function release(address to, uint256 amount) external {
        require(msg.sender == admin, "not admin");
        require(amount <= balance, "reserve");
        balance -= amount;
    }
}
