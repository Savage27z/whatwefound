// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    address public owner;
    mapping(address => uint256) public balances;

    constructor() {
        owner = msg.sender;
    }

    function deposit() external payable {
        balances[msg.sender] += msg.value;
    }

    function withdrawAll() external {
        payable(msg.sender).transfer(address(this).balance);
    }
}
