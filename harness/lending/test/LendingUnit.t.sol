// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {MockLendingPool} from "../src/MockLendingPool.sol";

/// @notice Stateless-fuzz tests for the exact boundaries of the money market.
///         Invariants find reachable states; these pin the arithmetic at the edge.
contract LendingUnitTest is Test {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant PRICE = 2_000e18;

    MockERC20 collateral;
    MockERC20 debt;
    MockLendingPool pool;
    address lp = address(0x11);
    address user = address(0x22);
    address liquidator = address(0x33);

    function setUp() public {
        collateral = new MockERC20("Wrapped Ether", "WETH", 18);
        debt = new MockERC20("USD Coin", "USDC", 18);
        pool = new MockLendingPool(collateral, debt, PRICE, 0.8e18, 0.85e18, 0.05e18);
        debt.mint(lp, 1e30);
        vm.startPrank(lp);
        debt.approve(address(pool), type(uint256).max);
        pool.provideLiquidity(1e28);
        vm.stopPrank();
        collateral.mint(user, 1e24);
        debt.mint(user, 1e24);
        debt.mint(liquidator, 1e30);
        vm.startPrank(user);
        collateral.approve(address(pool), type(uint256).max);
        debt.approve(address(pool), type(uint256).max);
        vm.stopPrank();
        vm.prank(liquidator);
        debt.approve(address(pool), type(uint256).max);
    }

    function _open(uint256 collateralAmount, uint256 borrowAmount) internal {
        vm.startPrank(user);
        pool.supplyCollateral(collateralAmount);
        if (borrowAmount > 0) pool.borrow(borrowAmount);
        vm.stopPrank();
    }

    function testFuzz_maxWithdrawIsTheExactHealthBoundary(uint96 collateralAmount, uint96 borrowAmount, uint96 draw)
        public
    {
        collateralAmount = uint96(bound(collateralAmount, 1e6, 1e22));
        _open(collateralAmount, 0);
        uint256 limit = pool.borrowLimitInValue(user);
        borrowAmount = uint96(bound(borrowAmount, 0, limit));
        if (borrowAmount > 0) {
            vm.prank(user);
            pool.borrow(borrowAmount);
        }

        uint256 maxW = pool.maxWithdraw(user);
        assertLe(maxW, pool.userCollateral(user));

        draw = uint96(bound(draw, 0, maxW));
        if (draw > 0) {
            vm.prank(user);
            pool.withdrawCollateral(draw);
            assertTrue(pool.isHealthy(user), "healthy after withdrawing up to maxWithdraw");
        }

        uint256 remaining = pool.maxWithdraw(user);
        if (remaining < pool.userCollateral(user) && remaining > 0) {
            vm.prank(user);
            pool.withdrawCollateral(remaining);
            assertTrue(pool.isHealthy(user), "healthy exactly at maxWithdraw");
            assertEq(pool.maxWithdraw(user), 0, "no headroom left");
        }
    }

    function testFuzz_withdrawOneWeiPastMaxReverts(uint96 collateralAmount, uint96 borrowAmount) public {
        collateralAmount = uint96(bound(collateralAmount, 1e6, 1e22));
        _open(collateralAmount, 0);
        uint256 limit = pool.borrowLimitInValue(user);
        borrowAmount = uint96(bound(borrowAmount, 1, limit));
        vm.prank(user);
        pool.borrow(borrowAmount);

        uint256 maxW = pool.maxWithdraw(user);
        uint256 over = maxW + 1;
        if (over > pool.userCollateral(user)) return;
        vm.prank(user);
        vm.expectRevert(MockLendingPool.Unhealthy.selector);
        pool.withdrawCollateral(over);
    }

    function testFuzz_borrowOneWeiPastLimitReverts(uint96 collateralAmount, uint96 borrowAmount) public {
        collateralAmount = uint96(bound(collateralAmount, 1e6, 1e22));
        _open(collateralAmount, 0);
        uint256 limit = pool.borrowLimitInValue(user);
        borrowAmount = uint96(bound(borrowAmount, 0, limit));
        if (borrowAmount > 0) {
            vm.prank(user);
            pool.borrow(borrowAmount);
        }
        uint256 maxB = pool.maxBorrow(user);
        vm.prank(user);
        vm.expectRevert(MockLendingPool.Unhealthy.selector);
        pool.borrow(maxB + 1);
    }

    function testFuzz_liquidationClearsPositionAndPaysBonus(uint96 collateralAmount, uint96 borrowAmount) public {
        collateralAmount = uint96(bound(collateralAmount, 1e9, 1e22));
        _open(collateralAmount, 0);
        uint256 limit = pool.borrowLimitInValue(user);
        borrowAmount = uint96(bound(borrowAmount, (limit * 7) / 10, limit));
        vm.prank(user);
        pool.borrow(borrowAmount);

        // Crash the price so the position is liquidatable.
        pool.setPrice(PRICE / 2);
        assertTrue(pool.isLiquidatable(user), "position should be liquidatable after a 50% drop");

        uint256 before = collateral.balanceOf(liquidator);
        uint256 debt = pool.userDebt(user);
        vm.prank(liquidator);
        pool.liquidate(user, debt);

        assertEq(pool.userDebt(user), 0, "debt cleared");
        assertGt(collateral.balanceOf(liquidator), before, "liquidator received collateral");
        assertTrue(pool.isHealthy(user), "liquidated account is healthy");
    }

    function test_interestAccrualKeepsBorrowsConsistent() public {
        _open(100e18, 1_000e18);
        uint256 debtBefore = pool.userDebt(user);
        vm.warp(block.timestamp + 365 days);
        pool.poke(user);
        assertGt(pool.userDebt(user), debtBefore, "interest accrued");
        assertEq(pool.totalBorrows(), pool.userDebt(user), "totalBorrows tracks userDebt");
    }
}
