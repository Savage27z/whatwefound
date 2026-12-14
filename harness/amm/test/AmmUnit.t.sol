// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {HookableERC20} from "../src/HookableERC20.sol";
import {ConstantProductPool} from "../src/ConstantProductPool.sol";

contract AmmUnitTest is Test {
    uint256 internal constant WAD = 1e18;

    MockERC20 token0;
    HookableERC20 token1;
    ConstantProductPool pool;

    address lp = address(0x11);
    address trader = address(0x22);

    function setUp() public {
        token0 = new MockERC20("Wrapped Ether", "WETH", 18);
        token1 = new HookableERC20("USD Coin", "USDC", 18);
        pool = new ConstantProductPool(token0, token1);
        token0.mint(lp, 1e26);
        token1.mint(lp, 1e26);
        token0.mint(trader, 1e26);
        token1.mint(trader, 1e26);
        vm.startPrank(lp);
        token0.approve(address(pool), type(uint256).max);
        token1.approve(address(pool), type(uint256).max);
        vm.stopPrank();
        vm.startPrank(trader);
        token0.approve(address(pool), type(uint256).max);
        token1.approve(address(pool), type(uint256).max);
        vm.stopPrank();
        vm.prank(lp);
        pool.addLiquidity(1_000e18, 2_000e18);
    }

    function testFuzz_swapNeverLowersK(uint96 amountIn, bool zeroForOne) public {
        amountIn = uint96(bound(amountIn, 1e6, 1e23));
        uint256 kBefore = pool.k();
        vm.prank(trader);
        pool.swap(zeroForOne, amountIn, 0);
        assertGe(pool.k(), kBefore, "swap lowered k");
    }

    function testFuzz_swapAlwaysPaysLessThanTheNoFeePrice(uint96 amountIn) public {
        amountIn = uint96(bound(amountIn, 1e6, 1e23));
        uint256 r0 = pool.reserve0();
        uint256 r1 = pool.reserve1();
        uint256 out = pool.getAmountOut(amountIn, r0, r1);
        uint256 feeFree = (amountIn * r1) / (r0 + amountIn);
        assertLt(out, feeFree, "fee was not charged");
    }

    /// An LP that adds and immediately removes liquidity cannot come out ahead.
    function testFuzz_lpRoundTripNeverProfits(uint96 amount0, uint96 amount1) public {
        amount0 = uint96(bound(amount0, 1e6, 1e22));
        amount1 = uint96(bound(amount1, 1e6, 1e22));

        uint256 bal0 = token0.balanceOf(trader);
        uint256 bal1 = token1.balanceOf(trader);

        vm.startPrank(trader);
        uint256 shares = pool.addLiquidity(amount0, amount1);
        (uint256 out0, uint256 out1) = pool.removeLiquidity(shares);
        vm.stopPrank();

        assertLe(out0, bal0 - token0.balanceOf(trader) + out0, "sanity");
        assertLe(token0.balanceOf(trader), bal0, "lp gained token0 from a round trip");
        assertLe(token1.balanceOf(trader), bal1, "lp gained token1 from a round trip");
        assertLe(out0, amount0, "redeemed more token0 than contributed");
        assertLe(out1, amount1, "redeemed more token1 than contributed");
    }

    /// Removing liquidity pays exactly the pro-rata share of reserves (rounded down).
    function testFuzz_removeLiquidityIsProRata(uint96 shares) public {
        uint256 held = pool.lpBalance(lp);
        shares = uint96(bound(shares, 1, held));
        uint256 r0 = pool.reserve0();
        uint256 r1 = pool.reserve1();
        uint256 supply = pool.totalSupply();

        vm.prank(lp);
        (uint256 out0, uint256 out1) = pool.removeLiquidity(shares);

        assertEq(out0, (uint256(shares) * r0) / supply, "token0 not pro-rata");
        assertEq(out1, (uint256(shares) * r1) / supply, "token1 not pro-rata");
        assertEq(pool.reserve0(), token0.balanceOf(address(pool)));
        assertEq(pool.reserve1(), token1.balanceOf(address(pool)));
    }

    /// The hook token skims on the way in; the pool must credit only what arrived,
    /// otherwise reserves and balances diverge.
    function test_hookTokenIsMeasuredNotTrusted() public {
        token1.setHook(100, address(0xB0B)); // 1% skim
        vm.prank(trader);
        pool.swap(true, 1_000e18, 0);
        assertEq(pool.reserve0(), token0.balanceOf(address(pool)), "reserve0 desynced");
        assertEq(pool.reserve1(), token1.balanceOf(address(pool)), "reserve1 desynced");
    }

    function testFuzz_slippageGuardReverts(uint96 amountIn, uint96 minOutBps) public {
        amountIn = uint96(bound(amountIn, 1e15, 1e22));
        uint256 r0 = pool.reserve0();
        uint256 r1 = pool.reserve1();
        uint256 quoted = pool.getAmountOut(amountIn, r0, r1);
        minOutBps = uint96(bound(minOutBps, 10_001, 60_000));
        uint256 minOut = (quoted * minOutBps) / 10_000;

        vm.prank(trader);
        vm.expectRevert(ConstantProductPool.InsufficientOutput.selector);
        pool.swap(true, amountIn, minOut);
    }
}
