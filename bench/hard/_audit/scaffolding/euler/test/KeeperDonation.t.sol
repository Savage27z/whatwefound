// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {RiskEngine} from "../src/RiskEngine.sol";
import {Reserves} from "../src/Reserves.sol";
import {IOracle, Market} from "../src/Market.sol";

contract MockOracle {
    uint256 public price;

    constructor(uint256 p) {
        price = p;
    }
}

/// @notice Scaffolding probe: `donateToReserves` lets a keeper act on any
///         account, and the health guard it leans on reports an unbounded score
///         when there is no debt, so a keeper can move a bystander's collareral
///         into the reserve while nothing backs a borrow.
///         Expectation: FAILS on the pre-patch sources (the collateral moves),
///         PASSES once a keeper needs an account that actually carries a borrow.
contract KeeperDonation is Test {
    Token dai;
    MockOracle oracle;
    RiskEngine risk;
    Reserves reserves;
    Market market;

    address supplier = address(0x5EED);
    address victim = address(0xBEEF);
    address keeper = address(0xCAFE);

    uint256 constant COLLATERAL = 1_000e18;
    uint256 constant BORROW = 500e18;
    uint256 constant DONATE = 100e18;

    function setUp() public {
        dai = new Token("Dai Stablecoin", "DAI", 18);
        oracle = new MockOracle(1e18);
        risk = new RiskEngine();
        reserves = new Reserves();
        market = new Market(IToken(address(dai)), risk, reserves, IOracle(address(oracle)));

        dai.mint(supplier, 100_000e18);
        vm.startPrank(supplier);
        dai.approve(address(market), type(uint256).max);
        market.supply(100_000e18);
        vm.stopPrank();

        dai.mint(victim, COLLATERAL);
        vm.startPrank(victim);
        dai.approve(address(market), type(uint256).max);
        market.post(COLLATERAL);
        vm.stopPrank();

        market.setKeeper(keeper, true);
    }

    function test_KeeperCannotTouchDebtFreeCollateral() public {
        vm.prank(keeper);
        try market.donateToReserves(victim, DONATE) {}
        catch {}

        emit log_named_uint("victim collateral", market.collateralOf(victim));
        emit log_named_uint("reserve balance", reserves.balance());

        assertEq(market.collateralOf(victim), COLLATERAL, "a keeper moved a third party's idle collateral");
        assertEq(reserves.balance(), 0, "the reserve was credited from an idle position");
    }

    function test_KeeperAndOwnerStillServeALiveBorrow() public {
        vm.prank(victim);
        market.borrow(BORROW);

        vm.prank(keeper);
        market.donateToReserves(victim, DONATE);
        assertEq(market.collateralOf(victim), COLLATERAL - DONATE, "a keeper donation on a covered borrow was refused");

        vm.prank(victim);
        market.donateToReserves(victim, DONATE);
        assertEq(market.collateralOf(victim), COLLATERAL - 2 * DONATE, "an owner donation was refused");
    }
}
