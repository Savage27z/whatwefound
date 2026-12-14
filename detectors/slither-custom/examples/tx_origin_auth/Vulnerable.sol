// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// RED: authorization keyed on tx.origin, which any contract the owner calls inherits.
contract WalletRed {
    address public owner;
    mapping(address => uint256) public credit;

    constructor() {
        owner = msg.sender;
    }

    function sweep(address to) external {
        require(tx.origin == owner, "not owner");
        uint256 bal = address(this).balance;
        (bool ok, ) = to.call{value: bal}("");
        require(ok);
        credit[to] += bal;
    }

    receive() external payable {}
}
