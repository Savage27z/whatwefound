// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// GREEN: same flow authorized on msg.sender.
contract WalletSafe {
    address public owner;
    mapping(address => uint256) public credit;

    error NotOwner();

    constructor() {
        owner = msg.sender;
    }

    function sweep(address to) external {
        if (msg.sender != owner) revert NotOwner();
        uint256 bal = address(this).balance;
        (bool ok, ) = to.call{value: bal}("");
        require(ok);
        credit[to] += bal;
    }

    receive() external payable {}
}
