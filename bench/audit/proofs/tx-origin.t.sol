// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Phish {
    Protocol p;
    constructor(Protocol _p) { p = _p; }
    function attack() external { p.withdraw(); }
}

contract ResidualTest is Test {
    function test_phishingReverts() public {
        Protocol p = new Protocol();
        vm.deal(address(this), 10e18);
        (bool s, ) = address(p).call{value: 10e18}("");
        assertTrue(s);
        Phish ph = new Phish(p);
        vm.expectRevert();
        ph.attack();
        assertEq(address(p).balance, 10e18, "phishing contract drained the wallet");
    }
}
