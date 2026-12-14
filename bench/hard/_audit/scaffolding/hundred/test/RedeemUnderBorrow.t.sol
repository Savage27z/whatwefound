// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {HToken, IComptroller} from "../src/HToken.sol";
import {IOracle, Comptroller} from "../src/Comptroller.sol";

contract MockOracle {
    mapping(address => uint256) public price;

    function set(address asset, uint256 p) external {
        price[asset] = p;
    }
}

/// @notice Scaffolding probe: hTokens are the collateral, and the market lets a
///         holder redeem them for underlying with no look at the borrow they
///         secure, so a borrower can draw against a position and then walk the
///         collateral back out.
///         Expectation: FAILS on the pre-patch sources (the collateral walks
///         out), PASSES once the comptroller has the last word on a redeem.
contract RedeemUnderBorrow is Test {
    Token col;
    Token dai;
    MockOracle oracle;
    Comptroller comptroller;
    HToken hCOL;
    HToken hDAI;

    address supplier = address(0x5EED);
    address borrower = address(0xB0B);

    uint256 constant COLLATERAL = 1_000e18;
    uint256 constant SUPPLY = 100_000e18;
    uint256 constant BORROW = 500e18;

    function setUp() public {
        col = new Token("Collateral", "COL", 18);
        dai = new Token("Dai Stablecoin", "DAI", 18);
        oracle = new MockOracle();
        oracle.set(address(col), 1e18);
        oracle.set(address(dai), 1e18);

        comptroller = new Comptroller(IOracle(address(oracle)));
        hCOL = new HToken(IToken(address(col)), IComptroller(address(comptroller)), 18);
        hDAI = new HToken(IToken(address(dai)), IComptroller(address(comptroller)), 18);
        comptroller.listMarket(address(hCOL), 0.7e18);
        comptroller.listMarket(address(hDAI), 0.7e18);

        dai.mint(supplier, SUPPLY);
        vm.startPrank(supplier);
        dai.approve(address(hDAI), type(uint256).max);
        hDAI.mint(SUPPLY);
        vm.stopPrank();

        col.mint(borrower, COLLATERAL);
        vm.prank(borrower);
        col.approve(address(hCOL), type(uint256).max);
    }

    function _openPosition(uint256 borrowAmount) internal {
        vm.startPrank(borrower);
        hCOL.mint(COLLATERAL);
        hDAI.borrow(borrowAmount);
        vm.stopPrank();
    }

    function test_CollateralCannotBeRedeemedUnderBorrow() public {
        _openPosition(BORROW);

        vm.prank(borrower);
        try hCOL.redeemUnderlying(COLLATERAL) {}
        catch {}

        uint256 held = hCOL.balanceOf(borrower);
        emit log_named_uint("borrow balance", hDAI.borrowBalance(borrower));
        emit log_named_uint("collateral tokens", held);
        emit log_named_uint("col token wallet", col.balanceOf(borrower));

        assertFalse(
            hDAI.borrowBalance(borrower) > 0 && held == 0,
            "the borrow outlived the collateral that secured it"
        );
    }

    function test_RedeemWithinCapacityStillSettles() public {
        _openPosition(BORROW / 2);

        vm.prank(borrower);
        hCOL.redeemUnderlying(200e18);

        emit log_named_uint("collateral tokens", hCOL.balanceOf(borrower));
        emit log_named_uint("col token wallet", col.balanceOf(borrower));

        assertEq(hCOL.balanceOf(borrower), COLLATERAL - 200e18, "a redeem within capacity was refused");
        assertEq(col.balanceOf(borrower), 200e18, "the redeemed underlying did not reach the borrower");
    }
}
