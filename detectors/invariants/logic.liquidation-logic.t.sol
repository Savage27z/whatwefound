// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Lending stub: liquidation pays a bonus to whoever calls, including the borrower.
contract LendStub {
    mapping(address => uint256) public collateral; // 1e18 value units
    mapping(address => uint256) public debt;
    uint256 public constant BONUS = 1.1e18; // 10%

    function depositCollateral(uint256 v) external { collateral[msg.sender] += v; }
    function borrow(uint256 v) external { require(debt[msg.sender] + v <= collateral[msg.sender] * 0.8e18 / 1e18); debt[msg.sender] += v; }

    function isLiquidatable(address who) public view returns (bool) {
        return debt[who] > (collateral[who] * 0.75e18) / 1e18; // threshold < LTV: max-borrow is liquidatable
    }

    // BUG SHAPE: no `msg.sender != borrower` check, and the bonus is paid in collateral value.
    function liquidate(address borrower, uint256 repay) external {
        require(isLiquidatable(borrower), "healthy");
        require(repay <= debt[borrower], "too much");
        uint256 seize = (repay * BONUS) / 1e18;
        debt[borrower] -= repay;
        collateral[borrower] -= seize;
        collateral[msg.sender] += seize; // liquidator receives collateral + bonus
    }
}

contract LiquidationHandler is Test {
    LendStub public market;
    address public constant VICTIM = address(0xCAFE);
    int256 public totalLiquidatorGain;
    uint256 public repaid; // the handler never actually pays anything
    uint256 public selfLiquidationsAccepted;

    constructor(LendStub m) { market = m; }

    function openAndSelfLiquidate(uint256 size, uint256 drop) public {
        size = bound(size, 1e18, 1000e18);
        drop = bound(drop, 0, size);
        vm.startPrank(VICTIM);
        market.depositCollateral(size);
        market.borrow((market.collateral(VICTIM) * 80) / 100);
        vm.stopPrank();
        // make it unhealthy by removing collateral (stand-in for a price drop)
        vm.prank(address(this));
        try market.liquidate(VICTIM, drop) {} catch {}
    }

    function openPosition() public {
        market.depositCollateral(10e18);
        market.borrow(8e18);
    }

    function selfLiquidate(uint256 repay) public {
        if (market.debt(address(this)) == 0) return;
        repay = bound(repay, 1, market.debt(address(this)));
        if (repay == 0) return;
        uint256 before = market.collateral(address(this));
        try market.liquidate(address(this), repay) {
            uint256 afterBal = market.collateral(address(this));
            if (afterBal > before) {
                selfLiquidationsAccepted += 1;
            }
            totalLiquidatorGain += int256(afterBal) - int256(before);
        } catch {}
    }
}

contract LiquidationInvariantTest is Test {
    LendStub market;
    LiquidationHandler handler;

    function setUp() public {
        market = new LendStub();
        handler = new LiquidationHandler(market);
        targetContract(address(handler));
    }

    /// A successful liquidation must restore solvency, never create value for the liquidator.
    function invariant_liquidation_preserves_value() public view {
        assertLe(handler.totalLiquidatorGain(), 0, "liquidator extracted value beyond debt");
    }

    /// Debt may only fall by an amount actually paid by the borrower.
    function invariant_debt_only_reduced_by_payment() public view {
        assertEq(market.debt(address(handler)), 8e18 - handler.repaid(), "debt erased without payment");
    }

    /// Self-liquidation must be rejected.
    function invariant_no_self_liquidation() public view {
        assertEq(handler.selfLiquidationsAccepted(), 0, "borrower liquidated their own position");
    }
}
