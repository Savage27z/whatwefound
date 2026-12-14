// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract ResidualTest is Test {
    function test_cannotHijackOwnerOrImpl() public {
        Delegate impl = new Delegate();
        Protocol proxy = new Protocol(address(impl));
        vm.deal(address(proxy), 10e18);
        vm.startPrank(address(0xA11CE));
        vm.expectRevert();
        proxy.upgradeTo(address(0xBAD));
        // delegate setOwner writes slot 0/1 in proxy storage: must not become proxy.owner()
        (bool ok, ) = address(proxy).call(abi.encodeWithSignature("setOwner(address)", address(0xA11CE)));
        assertTrue(ok);
        vm.stopPrank();
        assertEq(proxy.owner(), address(this), "slot collision let attacker take ownership");
        assertEq(proxy.implementation(), address(impl), "implementation hijacked");
        assertEq(address(proxy).balance, 10e18);
    }
}
