// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// GREEN: `initializer`-style flag, plus the implementation itself is locked in the
/// constructor so `initialize` can never run on the logic contract.
contract VaultInitSafe {
    address public owner;
    address public feeRecipient;
    bool public paused;
    bool private initialized;

    constructor() {
        initialized = true;
    }

    function initialize(address owner_) external {
        require(!initialized, "already initialized");
        initialized = true;
        owner = owner_;
        feeRecipient = owner_;
    }
}
