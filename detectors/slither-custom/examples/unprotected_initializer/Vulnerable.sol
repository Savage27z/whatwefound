// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// RED: implementation/proxy initializer with no `initializer` modifier and no
/// caller check: the first caller owns the contract.
contract VaultInitRed {
    address public owner;
    address public feeRecipient;
    bool public paused;

    function initialize(address owner_) external {
        owner = owner_;
        feeRecipient = owner_;
    }
}
