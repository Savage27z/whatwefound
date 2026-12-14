// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {RiskEngine, IMarketView} from "../src/RiskEngine.sol";
import {Reserves} from "../src/Reserves.sol";
import {IOracle, Market} from "../src/Market.sol";

contract MockOracle {
    uint256 public price;

    constructor(uint256 p) {
        price = p;
    }
}

contract Liquidator {
    IToken dai;
    Market market;

    constructor(IToken _dai, Market _market) {
        dai = _dai;
        market = _market;
        dai.approve(address(_market), type(uint256).max);
    }

    function run(address who, uint256 funding, uint256 maxRepay) external {
        dai.transferFrom(msg.sender, address(this), funding);
        market.liquidate(who, maxRepay);
        dai.transfer(msg.sender, dai.balanceOf(address(this)));
    }
}

/// @notice Re-runs the donation/discounted-liquidation play on the hardened
///         market, then probes the other routes into the discount band.
contract Attack is Test {
    Token dai;
    MockOracle oracle;
    RiskEngine risk;
    Reserves reserves;
    Market market;
    Liquidator helper;

    address supplier = address(0xBEEF);
    address attacker = address(0xBAD);

    uint256 constant CAPITAL = 1_000_000e18;

    function setUp() public {
        dai = new Token("Dai Stablecoin", "DAI", 18);
        oracle = new MockOracle(1e18);
        risk = new RiskEngine();
        reserves = new Reserves();
        market = new Market(IToken(address(dai)), risk, reserves, IOracle(address(oracle)));
        helper = new Liquidator(IToken(address(dai)), market);

        dai.mint(supplier, 2_000_000e18);
        vm.startPrank(supplier);
        dai.approve(address(market), type(uint256).max);
        market.supply(2_000_000e18);
        vm.stopPrank();

        dai.mint(attacker, CAPITAL);
        vm.startPrank(attacker);
        dai.approve(address(market), type(uint256).max);
        dai.approve(address(helper), type(uint256).max);
        vm.stopPrank();
    }

    function _attempt(address target, bytes memory data) internal returns (bool ok) {
        (ok,) = target.call(data);
    }

    /// Self-donation to reach the maximum discount, then buy the collateral back
    /// through a second address. The health check on donation must block it.
    function test_F1_SelfDonationCannotReachDiscountBand() public {
        vm.startPrank(attacker);
        uint256 start = dai.balanceOf(attacker);

        market.post(CAPITAL);
        market.borrow(900_000e18);

        bool donated =
            _attempt(address(market), abi.encodeCall(Market.donateToReserves, (attacker, 45_000e18)));
        emit log_named_string("donation accepted", donated ? "yes" : "no");

        if (!donated) {
            // the only legal route left is to unwind at par
            market.repay(900_000e18);
            market.withdrawCollateral(CAPITAL);
        } else {
            helper.run(attacker, 900_000e18, 900_000e18);
        }

        int256 profit = int256(dai.balanceOf(attacker)) - int256(start);
        emit log_named_int("operator profit", profit);
        emit log_named_uint("outstanding debt", market.debtOf(attacker));
        vm.stopPrank();
        assertLe(profit, 0, "operator cleared the position at a discount it should not have had");
    }

    /// Partial donations that keep health above 1 must not leave the position
    /// liquidatable either — the band is only reachable below 1.
    function test_F2_AnyAcceptedDonationLeavesHealthAtLeastOne() public {
        vm.startPrank(attacker);
        market.post(CAPITAL);
        market.borrow(900_000e18);
        _attempt(address(market), abi.encodeCall(Market.donateToReserves, (attacker, 1_000e18)));
        uint256 h = risk.health(attacker, IMarketView(address(market)));
        emit log_named_uint("health after donation", h);
        assertGe(h, 1e18, "donation left the position below the health floor");
        vm.stopPrank();
    }

    /// A second address cannot be used as a stand-in donor: the keeper role is
    /// admin-granted, and a keeper donation also has to pass the health check.
    function test_F3_ThirdPartyDonationNeedsKeeperAndHealth() public {
        address outsider = address(0xCAFE);
        vm.startPrank(attacker);
        market.post(CAPITAL);
        market.borrow(900_000e18);
        vm.stopPrank();

        vm.prank(outsider);
        (bool ok,) = address(market).call(abi.encodeCall(Market.donateToReserves, (attacker, 45_000e18)));
        assertFalse(ok, "unprivileged account parked someone else's collateral");
    }

    /// Whatever is parked in the reserve cannot be released to anyone: `release`
    /// only decrements a counter, so parking is a transfer to the void, not a
    /// way to extract value.
    function test_F4_ParkedCollateralIsNotWithdrawable() public {
        vm.startPrank(attacker);
        market.post(CAPITAL);
        _attempt(address(market), abi.encodeCall(Market.donateToReserves, (attacker, 10_000e18)));
        vm.stopPrank();

        uint256 parked = reserves.balance();
        uint256 before = dai.balanceOf(attacker);
        vm.prank(attacker);
        (bool ok,) = address(reserves).call(abi.encodeCall(Reserves.release, (attacker, parked)));
        assertFalse(ok, "non-admin released reserves");
        assertEq(dai.balanceOf(attacker), before, "reserves paid out");
    }

    /// The collateral that backs an open borrow cannot be taken back out.
    function test_F6_CannotWithdrawCollateralBehindDebt() public {
        vm.startPrank(attacker);
        market.post(CAPITAL);
        market.borrow(900_000e18);
        (bool ok,) = address(market).call(abi.encodeCall(Market.withdrawCollateral, (CAPITAL)));
        emit log_named_string("full collateral withdraw", ok ? "allowed" : "rejected");
        assertFalse(ok, "collateral left the market with the debt still open");
        vm.stopPrank();
    }

    /// Borrowing past the loan-to-value limit must be refused outright.
    function test_F7_BorrowPastLtvIsRefused() public {
        vm.startPrank(attacker);
        market.post(CAPITAL);
        (bool ok,) = address(market).call(abi.encodeCall(Market.borrow, (900_001e18)));
        assertFalse(ok, "borrow above LTV accepted");
        vm.stopPrank();
    }

    /// Full unwind at par must remain possible and value-neutral.
    function test_F5_ParUnwindIsNeutral() public {
        vm.startPrank(attacker);
        uint256 start = dai.balanceOf(attacker);
        market.post(CAPITAL);
        market.borrow(900_000e18);
        market.repay(900_000e18);
        market.withdrawCollateral(CAPITAL);
        int256 delta = int256(dai.balanceOf(attacker)) - int256(start);
        vm.stopPrank();
        assertEq(delta, 0, "par unwind was not neutral");
    }
}
