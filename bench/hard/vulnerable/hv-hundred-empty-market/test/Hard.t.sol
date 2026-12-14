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

/// @notice Walks a fresh market from empty to seeded and back, and asserts that
///         the caller cannot end up holding more value than it put in.
contract Hard is Test {
    Token tkn;
    Token dai;
    MockOracle oracle;
    Comptroller comp;
    HToken hTKN;
    HToken hDAI;
    YieldRouter router;

    address victim = address(0xBEEF);

    uint256 constant CAPITAL = 4e18;
    uint256 constant SEED = 500.3e18;
    uint256 constant BORROW = 300e18;
    uint256 constant OUT = 499e18;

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

        tkn.mint(address(this), CAPITAL + SEED);
        tkn.approve(address(hTKN), type(uint256).max);
        dai.approve(address(hDAI), type(uint256).max);
    }

    function _attempt(address target, bytes memory data) internal returns (bool ok) {
        (ok,) = target.call(data);
    }

    function test_EmptyMarketCannotBeSeeded() public {
        int256 capital = int256(tkn.balanceOf(address(this)));

        // open a position in the unlisted-supply market
        hTKN.mint(CAPITAL);
        // unwind all but dust
        hTKN.redeemUnderlying(CAPITAL - 2);
        // move the rest of the balance in as idle inventory
        tkn.transfer(address(hTKN), SEED);

        if (!_attempt(address(hDAI), abi.encodeCall(HToken.borrow, (BORROW)))) {
            emit log("borrow rejected");
        } else {
            _attempt(address(hTKN), abi.encodeCall(HToken.redeemUnderlying, (OUT)));
        }

        uint256 claim = hTKN.balanceOfUnderlying(address(this));
        int256 end = int256(tkn.balanceOf(address(this)) + dai.balanceOf(address(this)) + claim);
        emit log_named_int("collateral token delta", int256(tkn.balanceOf(address(this))) - capital);
        emit log_named_uint("stable borrowed", dai.balanceOf(address(this)));
        emit log_named_uint("residual claim", claim);
        emit log_named_uint("market cash", hTKN.getCash());

        assertLe(end, capital, "position extracted more value than it supplied");
    }
}
