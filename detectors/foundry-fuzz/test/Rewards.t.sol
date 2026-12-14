// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {RewardsBase, RewardsRed, RewardsGreen} from "../src/Rewards.sol";

contract RewardsHandler is Test {
    RewardsBase public pool;
    address[3] internal actors = [address(0x10000), address(0x20000), address(0x30000)];

    constructor(RewardsBase p) {
        pool = p;
    }

    function stake(uint256 who, uint256 amount) public {
        vm.prank(actors[who % 3]);
        pool.stake(bound(amount, 1e18, 1e24));
    }

    function unstake(uint256 who, uint256 amount) public {
        vm.prank(actors[who % 3]);
        pool.unstake(amount);
    }

    function warp(uint256 secondsForward) public {
        vm.warp(block.timestamp + (secondsForward % 600));
    }
}

contract RewardsRedTest is Test {
    RewardsRed pool;
    RewardsHandler handler;

    function setUp() public {
        pool = new RewardsRed();
        handler = new RewardsHandler(pool);
        targetContract(address(handler));
    }

    /// Promised rewards never exceed the tokens the pool actually holds.
    function invariant_rewards_backed() public view {
        assertLe(pool.totalOwed(), pool.poolBalance(), "pool owes more than it holds");
    }
}

contract RewardsGreenTest is Test {
    RewardsGreen pool;
    RewardsHandler handler;

    function setUp() public {
        pool = new RewardsGreen();
        handler = new RewardsHandler(pool);
        targetContract(address(handler));
    }

    function invariant_rewards_backed() public view {
        assertLe(pool.totalOwed(), pool.poolBalance(), "pool owes more than it holds");
    }
}
