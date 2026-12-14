// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {HookableERC20} from "../src/HookableERC20.sol";
import {ConstantProductPool} from "../src/ConstantProductPool.sol";
import {AmmHandler} from "./handler/AmmHandler.sol";

contract AmmInvariantsTest is Test {
    uint256 internal constant WAD = 1e18;

    MockERC20 token0;
    HookableERC20 token1;
    ConstantProductPool pool;
    AmmHandler handler;

    address[] internal actors;

    function setUp() public {
        token0 = new MockERC20("Wrapped Ether", "WETH", 18);
        token1 = new HookableERC20("USD Coin", "USDC", 18);
        pool = new ConstantProductPool(token0, token1);

        for (uint256 i = 0; i < 4; i++) {
            address a = address(uint160(0xC000 + i));
            actors.push(a);
            token0.mint(a, 1e26);
            token1.mint(a, 1e26);
        }

        handler = new AmmHandler(pool, actors);
        targetContract(address(handler));

        // Seed: every binding must succeed at least once before the fuzzer starts.
        handler.addLiquidity(0, 1_000e18, 2_000e18);
        handler.addLiquidity(1, 100e18, 100e18);
        handler.swap(2, true, 10e18);
        handler.swap(3, false, 10e18);
        handler.swapWithMinOut(2, true, 5e18, 9_000);
        handler.removeLiquidity(1, 50e18);
        handler.setHookFee(50, false);
        handler.swap(2, true, 1e18);
        handler.setHookFee(0, false);
    }

    // 1. k never decreases. Normalised by LP supply so liquidity adds/removes do
    //    not look like k changes: (r0*r1)/L^2 is k per LP share, which only fees
    //    can raise. The tolerance is integer-division dust only.
    function invariant_kNeverDecreasesPerLpShare() public view {
        uint256 nk = pool.normalizedK();
        uint256 slack = 8 + 1e18 / (pool.totalSupply() == 0 ? 1 : pool.totalSupply());
        assertGe(nk + slack, handler.ghostKHighWater(), "k per LP share decreased");
    }

    // 2. The swap path itself never lowers k, recorded at call time.
    function invariant_swapNeverLowersK() public view {
        assertFalse(handler.ghostKDecreaseSeen(), "a swap lowered k");
        assertGe(handler.ghostMinSwapRatio(), WAD, "min kAfter/kBefore over all swaps fell below 1");
    }

    // 3. Reserves are exactly the tokens the pool holds.
    function invariant_reservesMatchBalances() public view {
        assertEq(pool.reserve0(), token0.balanceOf(address(pool)), "reserve0 != balance0");
        assertEq(pool.reserve1(), token1.balanceOf(address(pool)), "reserve1 != balance1");
    }

    // 4. LP shares are fully backed: no LP (or the locked minimum) can claim more
    //    than the reserves actually hold, and totalSupply is the sum of balances.
    function invariant_lpClaimsAreBackedByReserves() public view {
        uint256 supply = pool.totalSupply();
        if (supply == 0) return;
        uint256 claims0;
        uint256 claims1;
        uint256 sumShares = pool.MINIMUM_LIQUIDITY();
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            uint256 bal = pool.lpBalance(handler.actorAt(i));
            claims0 += (bal * pool.reserve0()) / supply;
            claims1 += (bal * pool.reserve1()) / supply;
            sumShares += bal;
        }
        claims0 += (pool.MINIMUM_LIQUIDITY() * pool.reserve0()) / supply;
        claims1 += (pool.MINIMUM_LIQUIDITY() * pool.reserve1()) / supply;
        assertLe(claims0, pool.reserve0(), "LP claims in token0 exceed reserve0");
        assertLe(claims1, pool.reserve1(), "LP claims in token1 exceed reserve1");
        assertEq(sumShares, supply, "totalSupply != sum of LP balances + locked minimum");
    }

    // 5. Swaps actually charge the fee: the quoted output is strictly below the
    //    fee-free constant-product output, and it matches the feeBps formula.
    function invariant_swapsChargeTheFee() public view {
        uint256 r0 = pool.reserve0();
        uint256 r1 = pool.reserve1();
        if (r0 == 0 || r1 == 0) return;
        uint256 amountIn = r0 / 100;
        if (amountIn == 0) return;
        uint256 withFee = pool.getAmountOut(amountIn, r0, r1);
        uint256 feeFree = (amountIn * r1) / (r0 + amountIn);
        uint256 net = amountIn * (10_000 - pool.feeBps());
        uint256 expected = (net * r1) / (r0 * 10_000 + net);
        assertEq(withFee, expected, "swap quote does not match feeBps");
        // Below ~1e6 base units the 0.3% fee rounds to nothing, so only assert the
        // strict inequality where integer arithmetic can still express it.
        if (feeFree >= 1e6) assertLt(withFee, feeFree, "swap quote is fee-free");
    }

    function invariant_handlerExercisedEveryPath() public view {
        assertGt(handler.addCalls(), 0, "addLiquidity never succeeded");
        assertGt(handler.removeCalls(), 0, "removeLiquidity never succeeded");
        assertGt(handler.swapCalls(), 0, "swap never succeeded");
        assertGt(handler.hookChanges(), 0, "token hook never changed");
    }
}
