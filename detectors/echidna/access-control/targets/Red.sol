// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Privileged setters, RED variant: no access control at all.
contract AccessRed {
    address public immutable deployer;
    address public feeRecipient;
    uint256 public feeBps = 100;
    bool public paused;
    address public lastWriter;

    constructor() {
        deployer = msg.sender;
        feeRecipient = msg.sender;
    }

    function setFeeRecipient(address r) external {
        lastWriter = msg.sender;
        feeRecipient = r;
    }

    function setFeeBps(uint256 b) external {
        lastWriter = msg.sender;
        feeBps = b % 10_001;
    }

    function setPaused(bool p) external {
        lastWriter = msg.sender;
        paused = p;
    }

    /// Property: the only account that ever writes privileged state is the deployer.
    function echidna_only_deployer_writes() public view returns (bool) {
        return lastWriter == address(0) || lastWriter == deployer;
    }
}
