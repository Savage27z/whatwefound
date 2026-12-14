// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {MockLendingPool} from "../src/MockLendingPool.sol";
import {LendingHandler} from "./handler/LendingHandler.sol";

contract LendingInvariantsTest is Test {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant BASE_PRICE = 2_000e18;

    MockERC20 collateral;
    MockERC20 debt;
    MockLendingPool pool;
    LendingHandler handler;

    address[] internal actors;
    address internal lender = address(0xA11CE);

    function setUp() public {
        collateral = new MockERC20("Wrapped Ether", "WETH", 18);
        debt = new MockERC20("USD Coin", "USDC", 18);
        pool = new MockLendingPool(collateral, debt, BASE_PRICE, 0.8e18, 0.85e18, 0.05e18);

        for (uint256 i = 0; i < 4; i++) {
            address a = address(uint160(0xBEEF + i));
            actors.push(a);
            collateral.mint(a, 1e27);
            debt.mint(a, 1e27);
        }
        // Deep lender so borrowing is never blocked by an artificial liquidity wall.
        debt.mint(lender, 1e30);
        vm.startPrank(lender);
        debt.approve(address(pool), type(uint256).max);
        pool.provideLiquidity(1e28);
        vm.stopPrank();

        handler = new LendingHandler(pool, actors);
        targetContract(address(handler));

        // Deterministic seed: every binding must have succeeded at least once
        // before the fuzzer starts, otherwise "call count > 0" is a lie.
        handler.depositCollateral(0, 100e18);
        handler.borrow(0, 100_000e18);
        handler.withdrawBeyondAllowance(0, 1e18); // rejected by the health check
        handler.borrowBeyondLimit(0, 1e18); // rejected by the collateral factor
        handler.repay(0, 10_000e18);
        handler.withdrawCollateral(0, 1e18);
        handler.depositCollateral(1, 100e18);
        handler.borrow(1, 160_000e18);
        handler.liquidate(1, 2, 1e18); // no-op: position is healthy
        handler.movePrice(0); // -90%: forces keeper liquidations
        handler.movePrice(type(uint256).max); // back to base price
        handler.warp(1 days);
        handler.donate(1e18);
    }

    // 1. sum(debt) <= sum(collateral value * threshold)
    //
    // Threshold here is the liquidation threshold: an account above it is
    // liquidatable, and the handler liquidates, so the aggregate can only stay
    // inside the bound. Using the (lower) collateral factor would let a legal
    // account sit in the buffer between the two thresholds; see README.
    function invariant_protocolSolvency() public view {
        uint256 sumDebtValue;
        uint256 sumCollateralValue;
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            address a = handler.actorAt(i);
            sumDebtValue += pool.debtValue(a);
            sumCollateralValue += pool.collateralValue(a);
        }
        uint256 allowed = (sumCollateralValue * pool.liquidationThreshold()) / WAD;
        assertLe(sumDebtValue, allowed, "sum(debt) exceeds sum(collateral * liquidation threshold)");
    }

    // 2. no account can withdraw more than its healthy allowance
    function invariant_cannotWithdrawOrBorrowBeyondAllowance() public view {
        assertEq(handler.overAllowanceWithdraws(), 0, "withdrew past maxWithdraw");
        assertEq(handler.overLimitBorrows(), 0, "borrowed past maxBorrow");
        assertGt(handler.blockedWithdraws(), 0, "over-allowance withdraws were never attempted");
    }

    // 3. totalBorrows == sum(userDebt)
    function invariant_totalBorrowsEqualsSumOfUserDebt() public view {
        uint256 sum;
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            sum += pool.userDebt(handler.actorAt(i));
        }
        assertEq(pool.totalBorrows(), sum, "totalBorrows != sum(userDebt)");
        assertEq(handler.ghostSumDebt(), sum, "ghost debt drifted from sum(userDebt)");
    }

    // 4. the protocol never holds less of an asset than its accounting claims
    function invariant_poolHoldsAtLeastItsAccounting() public view {
        assertGe(collateral.balanceOf(address(pool)), pool.totalCollateral(), "collateral shortfall");
        assertGe(debt.balanceOf(address(pool)), pool.liquidity(), "debt asset shortfall");

        uint256 sumCollateral;
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            sumCollateral += pool.userCollateral(handler.actorAt(i));
        }
        assertEq(pool.totalCollateral(), sumCollateral, "totalCollateral != sum(userCollateral)");
        assertEq(handler.ghostSumCollateral(), sumCollateral, "ghost collateral drifted");
    }

    function invariant_badDebtAccounting() public view {
        assertEq(handler.ghostBadDebtSeen(), pool.badDebt(), "ghost bad debt != pool.badDebt");
    }

    // Proof the handler actually did things; a handler that reverts on every call
    // would make every invariant above vacuously true.
    function invariant_handlerExercisedEveryPath() public view {
        assertGt(handler.depositCalls(), 0, "deposit never succeeded");
        assertGt(handler.withdrawCalls(), 0, "withdraw never succeeded");
        assertGt(handler.borrowCalls(), 0, "borrow never succeeded");
        assertGt(handler.repayCalls(), 0, "repay never succeeded");
        assertGt(handler.liquidationCalls(), 0, "liquidation never succeeded");
        assertGt(handler.priceMoves(), 0, "price never moved");
        assertGt(handler.warps(), 0, "time never advanced");
    }
}
