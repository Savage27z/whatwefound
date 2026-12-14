// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Evil {
    function pwn() external {
        payable(msg.sender).transfer(address(this).balance);
    }
}

contract Protocol {
    address public owner;
    mapping(address => bool) public allowedTarget;

    constructor() {
        owner = msg.sender;
    }

    function deposit() external payable {}

    function execute(address target, bytes calldata data) external {
        require(msg.sender == owner, "not owner");
        require(allowedTarget[target], "target not allowed");
        (bool ok, ) = target.delegatecall(data);
        require(ok, "exec failed");
    }

    receive() external payable {}
}
