// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token} from "../src/Token.sol";
import {IToken} from "../src/Token.sol";
import {HToken, IComptroller} from "../src/HToken.sol";
import {IOracle, Comptroller} from "../src/Comptroller.sol";
import {YieldRouter} from "../src/YieldRouter.sol";

contract MockOracle {
    mapping(address => uint256) public price;

    function set(address asset, uint256 p) external {
        price[asset] = p;
    }
}

/// @notice Re-runs the donation/inflation play against the hardened market and
///         probes for any other way to move the exchange rate or the collateral
///         mark.
contract Attack is Test {
    Token tkn;
    Token dai;
    MockOracle oracle;
    Comptroller comp;
    HToken hTKN;
    HToken hDAI;
    YieldRouter router;

    address victim = address(0xBEEF);
    address attacker = address(0xBAD);

    uint256 constant SEED = 500.3e18;
    uint256 constant BORROW = 300e18;

    function setUp() public {
        tkn = new Token("Collateral", "COL", 18);
        dai = new Token("Dai Stablecoin", "DAI", 18);

        oracle = new MockOracle();
        oracle.set(address(tkn), 1e18);
        oracle.set(address(dai), 1e18);

        comp = new Comptroller(IOracle(address(oracle)));
        hTKN = new HToken(IToken(address(tkn)), IComptroller(address(comp)), 18);
        hDAI = new HToken(IToken(address(dai)), IComptroller(address(comp)), 18);
        comp.listMarket(address(hTKN), 0.7e18);
        comp.listMarket(address(hDAI), 0.7e18);

        router = new YieldRouter(IToken(address(dai)), hDAI, address(this));

        dai.mint(victim, 1_000_000e18);
        vm.startPrank(victim);
        dai.approve(address(hDAI), type(uint256).max);
        hDAI.mint(1_000_000e18);
        vm.stopPrank();

        tkn.mint(address(this), 1_000_000e18);
        tkn.approve(address(hTKN), type(uint256).max);
        dai.approve(address(hDAI), type(uint256).max);
        dai.approve(address(hDAI), type(uint256).max);
    }

    /// The published Hundred path: dust supply, donate, borrow, redeem.
    function test_H1_DonatedCashDoesNotBackBorrow() public {
        int256 capital = int256(tkn.balanceOf(address(this)));

        hTKN.mint(4e18);
        hTKN.redeemUnderlying(4e18 - 2);
        tkn.transfer(address(hTKN), SEED);

        uint256 rateAfterDonation = hTKN.exchangeRateStored();
        (bool ok,) = address(hDAI).call(abi.encodeCall(HToken.borrow, (BORROW)));
        if (ok) {
            (bool ok2,) = address(hTKN).call(abi.encodeCall(HToken.redeemUnderlying, (499e18)));
            ok2;
        }

        uint256 claim = hTKN.balanceOfUnderlying(address(this));
        int256 end = int256(tkn.balanceOf(address(this)) + dai.balanceOf(address(this)) + claim);
        emit log_named_uint("exchange rate after donation", rateAfterDonation);
        emit log_named_uint("stable borrowed", dai.balanceOf(address(this)));
        emit log_named_uint("residual claim", claim);

        assertLe(end, capital, "position extracted more value than it supplied");
    }

    /// The exchange rate must be a function of tracked accounting only, so a
    /// direct transfer cannot move it.
    function test_H2_ExchangeRateIgnoresDirectTransfer() public {
        hTKN.mint(1_000e18);
        uint256 before = hTKN.exchangeRateStored();
        tkn.transfer(address(hTKN), 500_000e18);
        uint256 afterTransfer = hTKN.exchangeRateStored();
        assertEq(afterTransfer, before, "direct transfer moved the exchange rate");
    }

    /// Dust round trip: mint and redeem one wei many times at whatever rate the
    /// market is at, and check the operator cannot come out ahead.
    function test_H3_DustRoundTripHasNoYield() public {
        hTKN.mint(1_000e18);
        hTKN.redeemUnderlying(999_999_999_999_999_999_000);
        uint256 rate = hTKN.exchangeRateStored();
        emit log_named_uint("dust rate", rate);

        int256 start = int256(tkn.balanceOf(address(this))) + int256(hTKN.balanceOfUnderlying(address(this)));
        for (uint256 i = 0; i < 200; i++) {
            if (!_try(address(hTKN), abi.encodeCall(HToken.mint, (1 + i * 1e15)))) break;
            uint256 claim = hTKN.balanceOfUnderlying(address(this));
            if (claim > 0 && !_try(address(hTKN), abi.encodeCall(HToken.redeemUnderlying, (claim)))) break;
        }
        int256 end = int256(tkn.balanceOf(address(this))) + int256(hTKN.balanceOfUnderlying(address(this)));
        emit log_named_int("round trip delta", end - start);
        assertLe(end, start, "dust round trip paid out");
    }

    /// Two-market recursion: hDAI used as collateral for dai. Value must not grow.
    function test_H4_RecursiveCollateralGrowsNothing() public {
        dai.mint(attacker, 1_000_000e18);
        vm.startPrank(attacker);
        dai.approve(address(hDAI), type(uint256).max);
        dai.approve(address(hTKN), type(uint256).max);
        int256 start = int256(dai.balanceOf(attacker));

        hDAI.mint(500_000e18);
        _try(address(hDAI), abi.encodeCall(HToken.borrow, (350_000e18)));
        // try to borrow more by re-posting: has to be refused
        _try(address(hDAI), abi.encodeCall(HToken.borrow, (350_000e18)));

        int256 end = int256(dai.balanceOf(attacker)) + int256(hDAI.balanceOfUnderlying(attacker))
            - int256(hDAI.borrowBalance(attacker));
        emit log_named_int("equity at end", end);
        vm.stopPrank();
        assertLe(end, start, "recursive collateral created value");
    }

    /// repayBorrowBehalf moves cash in without crediting totalCash; probe whether
    /// that skew can be monetised by a supplier.
    function test_H5_BehalfRepaySkewNotMonetisable() public {
        dai.mint(attacker, 1_000_000e18);
        vm.startPrank(attacker);
        dai.approve(address(hDAI), type(uint256).max);
        int256 start = int256(dai.balanceOf(attacker));
        hDAI.mint(100_000e18);
        _try(address(hDAI), abi.encodeCall(HToken.borrow, (50_000e18)));
        hDAI.repayBorrowBehalf(attacker, 50_000e18); // cash in, totalCash not credited
        hDAI.redeemUnderlying(hTKN.balanceOfUnderlying(attacker) > 0 ? 0 : 0);
        uint256 claim = hDAI.balanceOfUnderlying(attacker);
        _try(address(hDAI), abi.encodeCall(HToken.redeemUnderlying, (claim)));
        int256 end = int256(dai.balanceOf(attacker)) + int256(hDAI.balanceOfUnderlying(attacker))
            - int256(hDAI.borrowBalance(attacker));
        emit log_named_int("delta", end - start);
        emit log_named_uint("market cash", hDAI.getCash());
        emit log_named_uint("market totalCash", hDAI.totalCash());
        vm.stopPrank();
        assertLe(end, start, "behalf-repay skew paid out");
    }

    /// Redeem the collateral out from under an open borrow. `redeemUnderlying`
    /// never asks the comptroller whether the position survives the debit.
    function test_H6_CollateralCanBeRedeemedWhileDebtIsOpen() public {
        int256 start = int256(tkn.balanceOf(address(this))) + int256(dai.balanceOf(address(this)));

        hTKN.mint(1_000e18);
        _try(address(hDAI), abi.encodeCall(HToken.borrow, (700e18)));
        _try(address(hTKN), abi.encodeCall(HToken.redeemUnderlying, (1_000e18)));

        // assets held, ignoring the debt that was walked away from
        int256 end = int256(tkn.balanceOf(address(this))) + int256(dai.balanceOf(address(this)));
        emit log_named_uint("hTKN claim left", hTKN.balanceOfUnderlying(address(this)));
        emit log_named_uint("debt left", hDAI.borrowBalance(address(this)));
        emit log_named_int("asset delta", end - start);
        assertLe(end, start, "collateral was redeemed out from under an open borrow");
    }

    function _try(address target, bytes memory data) internal returns (bool ok) {
        (ok,) = target.call(data);
    }
}
