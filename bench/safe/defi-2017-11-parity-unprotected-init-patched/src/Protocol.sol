// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    address public owner;
    bool public initialized;

    constructor() {
        owner = msg.sender;
        initialized = true;
    }

    function initWallet(address _owner) external {
        require(!initialized, "already initialized");
        owner = _owner;
        initialized = true;
    }

    function emergencyDrain() external {
        require(msg.sender == owner, "not owner");
        payable(owner).transfer(address(this).balance);
    }

    receive() external payable {}
}
