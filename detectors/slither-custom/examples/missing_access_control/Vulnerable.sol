// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// RED: fee recipient and pause switch are writable by any account.
contract VaultFeeRed {
    address public owner;
    address public feeRecipient;
    uint256 public feeBps;
    bool public paused;

    constructor() {
        owner = msg.sender;
        feeRecipient = msg.sender;
        feeBps = 100;
    }

    function deposit() external payable {}

    function setFeeRecipient(address recipient) external {
        feeRecipient = recipient;
    }

    function setFeeBps(uint256 bps) external {
        feeBps = bps;
    }

    function setPaused(bool p) external {
        paused = p;
    }
}
