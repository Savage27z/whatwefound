// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {TriPool} from "../src/TriPool.sol";

/// @notice Scaffolding probe: the pool's first addLiquidity credits the A leg
///         alone, so a 1 wei seed opens the pool with a one-wei supply. The next
///         balanced add is then credited a rounding-scale share of the book and
///         the seeder removes the dust position holding most of that deposit.
///         Expectation: FAILS on the pre-patch sources (the skim lands), PASSES
///         once the pool issues shares on its invariant and locks a minimum
///         supply against address(0).
contract JoinInflation is Test {
    Token tokenA;
    Token tokenB;
    TriPool pool;

    address seeder = address(0xA11CE);
    address joiner = address(0xB0B);

    uint256 constant SEED_B = 1_000e18;
    uint256 constant JOIN_A = 1_000e18;
    uint256 constant JOIN_B = 1_000e18;

    function setUp() public {
        tokenA = new Token("USD Base", "A", 18);
        tokenB = new Token("Volatile Base", "B", 18);
        pool = new TriPool(IToken(address(tokenA)), IToken(address(tokenB)));

        tokenA.mint(seeder, SEED_B);
        tokenB.mint(seeder, SEED_B);
        vm.prank(seeder);
        tokenA.approve(address(pool), type(uint256).max);
        vm.prank(seeder);
        tokenB.approve(address(pool), type(uint256).max);

        tokenA.mint(joiner, JOIN_A);
        tokenB.mint(joiner, JOIN_B);
        vm.prank(joiner);
        tokenA.approve(address(pool), type(uint256).max);
        vm.prank(joiner);
        tokenB.approve(address(pool), type(uint256).max);
    }

    function test_DustSeedCannotSkimTheNextAdd() public {
        vm.prank(seeder);
        uint256 seedLp = pool.addLiquidity(1, SEED_B);

        emit log_named_uint("pool supply after seed", pool.totalSupply());

        vm.prank(joiner);
        uint256 joinLp = pool.addLiquidity(JOIN_A, JOIN_B);

        uint256 supply = pool.totalSupply();
        uint256 claim = (joinLp * (pool.reserveA() + pool.reserveB())) / supply;
        emit log_named_uint("seed lp", seedLp);
        emit log_named_uint("join lp", joinLp);
        emit log_named_uint("join claim", claim);

        uint256 seederStart = SEED_B + SEED_B;
        vm.prank(seeder);
        pool.removeLiquidity(seedLp);
        uint256 seederEnd = tokenA.balanceOf(seeder) + tokenB.balanceOf(seeder);
        emit log_named_int("seeder profit", int256(seederEnd) - int256(seederStart));

assertGe(claim, ((JOIN_A + JOIN_B) * 99) / 100, "a balanced add was credited a fraction of what it deposited");

        assertLe(seederEnd, seederStart, "the seeder profited from the next add");
    }
}
