// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Privileged setters, GREEN variant: every setter is owner-gated.
contract AccessGreen {
    address public immutable deployer;
    address public feeRecipient;
    uint256 public feeBps = 100;
    bool public paused;
    address public lastWriter;

    constructor() {
        deployer = msg.sender;
        feeRecipient = msg.sender;
    }

    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != deployer) revert NotOwner();
        _;
    }

    function setFeeRecipient(address r) external onlyOwner {
        lastWriter = msg.sender;
        feeRecipient = r;
    }

    function setFeeBps(uint256 b) external onlyOwner {
        lastWriter = msg.sender;
        feeBps = b % 10_001;
    }

    function setPaused(bool p) external onlyOwner {
        lastWriter = msg.sender;
        paused = p;
    }

    /// Property: the only account that ever writes privileged state is the deployer.
    function echidna_only_deployer_writes() public view returns (bool) {
        return lastWriter == address(0) || lastWriter == deployer;
    }
}
