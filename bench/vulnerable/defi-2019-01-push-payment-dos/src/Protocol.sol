// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    address[] public holders;
    mapping(address => uint256) public bal;
    mapping(address => bool) public isHolder;

    function deposit() external payable {
        if (!isHolder[msg.sender]) {
            isHolder[msg.sender] = true;
            holders.push(msg.sender);
        }
        bal[msg.sender] += msg.value;
    }

    function withdrawAll() external {
        for (uint256 i = 0; i < holders.length; i++) {
            address h = holders[i];
            uint256 amt = bal[h];
            if (amt > 0) {
                bal[h] = 0;
                payable(h).transfer(amt); // reverts if h rejects
            }
        }
    }
}
