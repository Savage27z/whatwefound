// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Delegate {
    address public owner;   // slot 0
    address public pending; // slot 1

    function setOwner(address o) external {
        owner = o;
    }
}

contract Protocol {
    // EIP-1967-style unstructured slots: delegate writes to slot 0/1 cannot reach these.
    bytes32 private constant IMPL_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
    bytes32 private constant OWNER_SLOT = 0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    constructor(address impl_) {
        assembly {
            sstore(IMPL_SLOT, impl_)
            sstore(OWNER_SLOT, caller())
        }
    }

    function owner() public view returns (address o) {
        assembly { o := sload(OWNER_SLOT) }
    }

    function implementation() public view returns (address i) {
        assembly { i := sload(IMPL_SLOT) }
    }

    function upgradeTo(address impl_) external {
        require(msg.sender == owner(), "not owner");
        assembly { sstore(IMPL_SLOT, impl_) }
    }

    fallback() external payable {
        address impl;
        assembly { impl := sload(IMPL_SLOT) }
        _delegate(impl);
    }

    receive() external payable {}

    function _delegate(address impl) internal {
        assembly {
            calldatacopy(0, 0, calldatasize())
            let r := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch r
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }
}
