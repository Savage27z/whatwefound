// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../../src/MockERC20.sol";
import {HookableERC20} from "../../src/HookableERC20.sol";
import {ConstantProductPool} from "../../src/ConstantProductPool.sol";

/// @notice Fuzz target for ConstantProductPool.
///
/// Bindings: addLiquidity, removeLiquidity, swap (both directions, with and
/// without a minimum-out), setHookFee (turns the token hook on and off so the
/// pool's "measure what arrived" logic is fuzzed).
///
/// Ghost variables:
///   ghostKHighWater      - ratchet of normalizedK (k per LP share)
///   ghostMinSwapRatio    - min over the run of kAfter/kBefore for a swap
///   ghostKDecreaseSeen   - set if any swap ever lowered k
///   ghostAdded/ghostRemoved per actor - LP contribution tracking
contract AmmHandler is Test {
    uint256 internal constant WAD = 1e18;

    ConstantProductPool public immutable pool;
    MockERC20 public immutable token0;
    HookableERC20 public immutable token1;

    address[] public actors;

    uint256 public ghostKHighWater;
    uint256 public ghostMinSwapRatio = type(uint256).max;
    bool public ghostKDecreaseSeen;

    uint256 public addCalls;
    uint256 public removeCalls;
    uint256 public swapCalls;
    uint256 public hookChanges;
    uint256 public rejectedCalls;

    constructor(ConstantProductPool _pool, address[] memory _actors) {
        pool = _pool;
        token0 = pool.token0();
        token1 = pool.token1();
        actors = _actors;
        for (uint256 i = 0; i < _actors.length; i++) {
            vm.prank(_actors[i]);
            token0.approve(address(pool), type(uint256).max);
            vm.prank(_actors[i]);
            token1.approve(address(pool), type(uint256).max);
        }
        ghostKHighWater = pool.normalizedK();
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 i) external view returns (address) {
        return actors[i];
    }

    function addLiquidity(uint256 actorSeed, uint256 amount0, uint256 amount1) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        amount0 = bound(amount0, 1, token0.balanceOf(a));
        amount1 = bound(amount1, 1, token1.balanceOf(a));
        vm.startPrank(a);
        try pool.addLiquidity(amount0, amount1) {
            addCalls++;
        } catch {
            rejectedCalls++;
        }
        vm.stopPrank();
        _closeK();
    }

    function removeLiquidity(uint256 actorSeed, uint256 shares) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        uint256 bal = pool.lpBalance(a);
        if (bal == 0) return;
        shares = bound(shares, 1, bal);
        vm.startPrank(a);
        try pool.removeLiquidity(shares) {
            removeCalls++;
        } catch {
            rejectedCalls++;
        }
        vm.stopPrank();
        _closeK();
    }

    function swap(uint256 actorSeed, bool zeroForOne, uint256 amountIn) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        uint256 bal = zeroForOne ? token0.balanceOf(a) : token1.balanceOf(a);
        if (bal == 0) return;
        amountIn = bound(amountIn, 1, bal);
        uint256 kBefore = pool.k();
        vm.startPrank(a);
        try pool.swap(zeroForOne, amountIn, 0) {
            swapCalls++;
            uint256 kAfter = pool.k();
            if (kAfter < kBefore) ghostKDecreaseSeen = true;
            uint256 ratio = kBefore == 0 ? type(uint256).max : (kAfter * WAD) / kBefore;
            if (ratio < ghostMinSwapRatio) ghostMinSwapRatio = ratio;
        } catch {
            rejectedCalls++;
        }
        vm.stopPrank();
        _closeK();
    }

    /// @notice Swap with a caller-supplied minimum, to exercise the slippage guard.
    function swapWithMinOut(uint256 actorSeed, bool zeroForOne, uint256 amountIn, uint256 minOutBps) external {
        address a = actors[bound(actorSeed, 0, actors.length - 1)];
        uint256 bal = zeroForOne ? token0.balanceOf(a) : token1.balanceOf(a);
        if (bal == 0) return;
        amountIn = bound(amountIn, 1, bal);
        (uint256 rIn, uint256 rOut) = zeroForOne ? (pool.reserve0(), pool.reserve1()) : (pool.reserve1(), pool.reserve0());
        uint256 quoted = pool.getAmountOut(amountIn, rIn, rOut);
        minOutBps = bound(minOutBps, 0, 20_000);
        uint256 minOut = (quoted * minOutBps) / 10_000;
        uint256 kBefore = pool.k();
        vm.startPrank(a);
        try pool.swap(zeroForOne, amountIn, minOut) {
            swapCalls++;
            uint256 kAfter = pool.k();
            if (kAfter < kBefore) ghostKDecreaseSeen = true;
        } catch {
            rejectedCalls++;
        }
        vm.stopPrank();
        _closeK();
    }

    function setHookFee(uint256 feeBps, bool burn) external {
        feeBps = bound(feeBps, 0, 300);
        token1.setHook(feeBps, burn ? address(0) : address(0xB0B));
        hookChanges++;
        _closeK();
    }

    function _closeK() internal {
        uint256 nk = pool.normalizedK();
        if (nk > ghostKHighWater) ghostKHighWater = nk;
    }
}
