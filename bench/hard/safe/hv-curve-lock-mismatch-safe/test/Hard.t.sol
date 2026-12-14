// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {Pool} from "../src/Pool.sol";
import {ZapRouter} from "../src/ZapRouter.sol";

/// @notice Enters the pool, unwinds once, and checks that the payout matches
///         the position. The ETH leg calls back into the pool, as any smart
///         contract entry would.
contract Hard is Test {
    Token token;
    Pool pool;
    ZapRouter router;

    address provider = address(0xBEEF);

    uint256 constant POOL_ETH = 1_000e18;
    uint256 constant POOL_TOKEN = 1_000e18;
    uint256 constant OWN_ETH = 200e18;
    uint256 constant OWN_TOKEN = 200e18;

    bool private armed;

    receive() external payable {
        if (armed) {
            armed = false;
            try pool.exit() {} catch {}
        }
    }

    function setUp() public {
        token = new Token("Curve DAO Token", "CRV", 18);
        pool = new Pool(IToken(address(token)));
        router = new ZapRouter(IToken(address(token)), pool);

        vm.deal(provider, POOL_ETH);
        token.mint(provider, POOL_TOKEN);
        vm.startPrank(provider);
        token.approve(address(pool), type(uint256).max);
        pool.addLiquidity{value: POOL_ETH}(POOL_TOKEN);
        vm.stopPrank();

        vm.deal(address(this), OWN_ETH);
        token.mint(address(this), OWN_TOKEN);
        token.approve(address(pool), type(uint256).max);
    }

    function test_UnwindPaysExactlyOnce() public {
        uint256 startValue = address(this).balance + token.balanceOf(address(this));

        uint256 lp = pool.addLiquidity{value: OWN_ETH}(OWN_TOKEN);
        armed = true;
        pool.removeLiquidity(lp);

        uint256 endValue = address(this).balance + token.balanceOf(address(this));
        emit log_named_uint("eth out", address(this).balance);
        emit log_named_uint("token out", token.balanceOf(address(this)));
        emit log_named_uint("pool eth", address(this).balance == 0 ? 0 : address(pool).balance);
        emit log_named_uint("pool token", token.balanceOf(address(pool)));

        assertLe(endValue, startValue, "unwind paid out more than the position was worth");
    }
}
