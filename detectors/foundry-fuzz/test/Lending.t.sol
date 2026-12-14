// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {LendingBase, LendingRed, LendingGreen} from "../src/Lending.sol";

contract LendingHandler is Test {
    LendingBase public market;
    address[3] internal actors = [address(0x10000), address(0x20000), address(0x30000)];

    constructor(LendingBase m) {
        market = m;
    }

    function faucet(uint256 who, uint256 amount) public {
        vm.prank(actors[who % 3]);
        market.faucet(amount);
    }

    function depositCollateral(uint256 who, uint256 amount) public {
        vm.prank(actors[who % 3]);
        market.depositCollateral(amount);
    }

    function borrow(uint256 who, uint256 amount) public {
        vm.prank(actors[who % 3]);
        market.borrow(amount);
    }

    function withdrawCollateral(uint256 who, uint256 amount) public {
        vm.prank(actors[who % 3]);
        market.withdrawCollateral(amount);
    }

    function repay(uint256 who, uint256 amount) public {
        vm.prank(actors[who % 3]);
        market.repay(amount);
    }
}

contract LendingRedTest is Test {
    LendingRed market;
    LendingHandler handler;

    function setUp() public {
        market = new LendingRed();
        handler = new LendingHandler(market);
        targetContract(address(handler));
    }

    /// Outstanding debt is always at least matched by collateral.
    function invariant_debt_covered() public view {
        assertTrue(market.isCovered(), "book insolvent: debt > collateral");
    }
}

contract LendingGreenTest is Test {
    LendingGreen market;
    LendingHandler handler;

    function setUp() public {
        market = new LendingGreen();
        handler = new LendingHandler(market);
        targetContract(address(handler));
    }

    function invariant_debt_covered() public view {
        assertTrue(market.isCovered(), "book insolvent: debt > collateral");
    }
}
