// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

abstract contract AccessBase {
    address public immutable deployer;
    address public feeRecipient;
    uint256 public feeBps = 100;
    bool public paused;
    address public lastWriter;

    constructor() {
        deployer = msg.sender;
        feeRecipient = msg.sender;
    }

    function setFeeRecipient(address r) public virtual;
    function setFeeBps(uint256 b) public virtual;
    function setPaused(bool p) public virtual;

    function onlyDeployerWrote() public view returns (bool) {
        return lastWriter == address(0) || lastWriter == deployer;
    }
}

contract AccessRed is AccessBase {
    function setFeeRecipient(address r) public override {
        lastWriter = msg.sender;
        feeRecipient = r;
    }

    function setFeeBps(uint256 b) public override {
        lastWriter = msg.sender;
        feeBps = b % 10_001;
    }

    function setPaused(bool p) public override {
        lastWriter = msg.sender;
        paused = p;
    }
}

contract AccessGreen is AccessBase {
    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != deployer) revert NotOwner();
        _;
    }

    function setFeeRecipient(address r) public override onlyOwner {
        lastWriter = msg.sender;
        feeRecipient = r;
    }

    function setFeeBps(uint256 b) public override onlyOwner {
        lastWriter = msg.sender;
        feeBps = b % 10_001;
    }

    function setPaused(bool p) public override onlyOwner {
        lastWriter = msg.sender;
        paused = p;
    }
}
