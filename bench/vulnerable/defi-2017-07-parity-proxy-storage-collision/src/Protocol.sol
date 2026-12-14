// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Delegate {
    address public owner;   // slot 0 -- collides with Protocol.implementation
    address public pending; // slot 1

    function setOwner(address o) external {
        owner = o;
    }
}

contract Protocol {
    address public implementation; // slot 0
    address public owner;          // slot 1

    constructor(address impl_) {
        implementation = impl_;
        owner = msg.sender;
    }

    function upgradeTo(address impl_) external {
        require(msg.sender == owner, "not owner");
        implementation = impl_;
    }

    fallback() external payable {
        _delegate(implementation);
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
