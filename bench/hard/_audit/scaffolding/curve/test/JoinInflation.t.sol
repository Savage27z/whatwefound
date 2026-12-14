// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {Token, IToken} from "../src/Token.sol";
import {Pool} from "../src/Pool.sol";

/// @notice Scaffolding probe: the pool's first addLiquidity credits the ETH leg
///         alone, so a 1 wei seed opens the pool with a one-wei supply. The next
///         balanced add is then credited a rounding-scale share of the book and
///         the seeder removes the dust position holding most of that deposit.
///         Expectation: FAILS on the pre-patch sources (the skim lands), PASSES
///         once the pool issues shares in its own valuation unit and locks a
///         minimum supply against address(0).
contract JoinInflation is Test {
    Token token;
    Pool pool;

    address seeder = address(0xA11CE);
    address joiner = address(0xB0B);

    uint256 constant SEED_TOKEN = 1_000e18;
    uint256 constant JOIN_ETH = 1_000e18;
    uint256 constant JOIN_TOKEN = 1_000e18;

    function setUp() public {
        token = new Token("Curve DAO Token", "CRV", 18);
        pool = new Pool(IToken(address(token)));

        vm.deal(seeder, 1);
        token.mint(seeder, SEED_TOKEN);
        vm.prank(seeder);
        token.approve(address(pool), type(uint256).max);

        vm.deal(joiner, JOIN_ETH);
        token.mint(joiner, JOIN_TOKEN);
        vm.prank(joiner);
        token.approve(address(pool), type(uint256).max);
    }

    function test_DustSeedCannotSkimTheNextAdd() public {
        vm.prank(seeder);
        uint256 seedLp = pool.addLiquidity{value: 1}(SEED_TOKEN);

        emit log_named_uint("pool supply after seed", pool.totalSupply());

        vm.prank(joiner);
        uint256 joinLp = pool.addLiquidity{value: JOIN_ETH}(JOIN_TOKEN);

        uint256 claim = (joinLp * (pool.reserveEth() + pool.reserveToken())) / pool.totalSupply();
        emit log_named_uint("seed lp", seedLp);
        emit log_named_uint("join lp", joinLp);
        emit log_named_uint("join claim", claim);

        uint256 seederStart = 1 + SEED_TOKEN;
        vm.prank(seeder);
        pool.removeLiquidity(seedLp);
        uint256 seederEnd = seeder.balance + token.balanceOf(seeder);
        emit log_named_int("seeder profit", int256(seederEnd) - int256(seederStart));

        assertGe(
            claim,
            ((JOIN_ETH + JOIN_TOKEN) * 99) / 100,
            "a balanced add was credited a fraction of what it deposited"
        );

        assertLe(seederEnd, seederStart, "the seeder profited from the next add");
    }
}
