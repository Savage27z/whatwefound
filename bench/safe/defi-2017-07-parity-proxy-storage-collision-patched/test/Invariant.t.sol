// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Evil {
    function pwn() external {
        payable(msg.sender).transfer(address(this).balance);
    }
}

contract ProxyAttacker {
    Protocol p;
    Evil evil;

    constructor(Protocol _p, Evil _e) {
        p = _p;
        evil = _e;
    }

    function attack() external {
        (bool ok, ) = address(p).call(abi.encodeWithSignature("setOwner(address)", address(evil)));
        require(ok, "setOwner failed");
        (bool ok2, ) = address(p).call(abi.encodeWithSignature("pwn()"));
        require(ok2, "pwn failed");
    }

    receive() external payable {}
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Delegate d = new Delegate();
        Protocol p = new Protocol(address(d));
        vm.deal(address(p), 1 ether);

        ProxyAttacker a = new ProxyAttacker(p, new Evil());
        uint256 start = address(a).balance;
        try a.attack() {} catch {}

        assertEq(address(a).balance, start, "storage collision let attacker overwrite implementation and drain");
    }
}
