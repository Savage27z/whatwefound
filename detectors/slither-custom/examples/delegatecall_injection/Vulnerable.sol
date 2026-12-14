// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// RED: the delegatecall target is a parameter, so the caller chooses the code that
/// executes in this contract's storage (and can overwrite `owner`).
contract ProxyRed {
    address public owner;
    bytes32 public slot1;

    constructor() {
        owner = msg.sender;
    }

    function execute(address target, bytes calldata data) external returns (bytes memory) {
        (bool ok, bytes memory ret) = target.delegatecall(data);
        require(ok, "delegatecall failed");
        return ret;
    }
}
