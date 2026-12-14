// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        uint256 pk = 0xA11CE;
        address owner = vm.addr(pk);
        address attacker = address(0xBAD);
        p.mint(owner, 500);
        uint256 deadline = block.timestamp + 1000;
        bytes32 h = keccak256(abi.encodePacked(owner, attacker, uint256(100), deadline));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, h);

        for (uint256 i = 0; i < 5; i++) {
            try p.transferWithSig(owner, attacker, 100, deadline, v, r, s) {} catch {}
        }

        assertLe(p.balanceOf(attacker), 100, "signature replay moved funds more than once");
    }
}
