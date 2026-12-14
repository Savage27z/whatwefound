// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        address a = address(0xA1);
        address b = address(0xB1);
        p.mint(address(this), 1000);

        address[] memory recv = new address[](2);
        recv[0] = a;
        recv[1] = b;

        uint256 supplyBefore = p.totalSupply();
        try p.batchTransfer(recv, 2 ** 255) {} catch {}

        // a receiver must not hold more than the entire pre-existing supply
        assertLe(p.balanceOf(a), supplyBefore, "overflow minted unbacked tokens");
    }
}
