// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// GREEN: the target lives in storage that only the owner can set, and the owner is
/// checked again at execution time.
contract ProxySafe {
    address public owner;
    address public implementation;
    bytes32 public slot1;

    error NotOwner();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address impl) {
        owner = msg.sender;
        implementation = impl;
    }

    function upgradeTo(address impl) external onlyOwner {
        implementation = impl;
    }

    function execute(bytes calldata data) external onlyOwner returns (bytes memory) {
        address target = implementation;
        (bool ok, bytes memory ret) = target.delegatecall(data);
        require(ok, "delegatecall failed");
        return ret;
    }
}
