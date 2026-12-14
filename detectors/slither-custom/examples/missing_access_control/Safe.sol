// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// GREEN: same slots, every privileged setter gated on msg.sender.
contract VaultFeeSafe {
    address public owner;
    address public feeRecipient;
    uint256 public feeBps;
    bool public paused;

    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor() {
        owner = msg.sender;
        feeRecipient = msg.sender;
        feeBps = 100;
    }

    function deposit() external payable {}

    function setFeeRecipient(address recipient) external onlyOwner {
        feeRecipient = recipient;
    }

    function setFeeBps(uint256 bps) external onlyOwner {
        feeBps = bps;
    }

    function setPaused(bool p) external onlyOwner {
        paused = p;
    }
}
