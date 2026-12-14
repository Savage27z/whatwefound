// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {StakingRewards} from "../src/StakingRewards.sol";
import {StakingHandler} from "./handler/StakingHandler.sol";

contract StakingInvariantsTest is Test {
    /// @dev Per-tick integer-division dust allowance. Four actors over 16k calls
    ///      lose at most ~1 wei each per tick, so 1e9 wei is ~1e-12 of a 1e21 reward.
    uint256 internal constant DUST = 1e9;

    MockERC20 stakeToken;
    MockERC20 rewardToken;
    StakingRewards staking;
    StakingHandler handler;

    address[] internal actors;
    address internal funder = address(0xF00D);

    function setUp() public {
        stakeToken = new MockERC20("Stake", "STK", 18);
        rewardToken = new MockERC20("Reward", "RWD", 18);
        staking = new StakingRewards(stakeToken, rewardToken);

        for (uint256 i = 0; i < 4; i++) {
            address a = address(uint160(0xD000 + i));
            actors.push(a);
            stakeToken.mint(a, 1e26);
        }
        rewardToken.mint(funder, 1e30);

        handler = new StakingHandler(staking, actors, funder);
        targetContract(address(handler));

        // Seed: fund a period, get every binding to succeed at least once.
        handler.fund(7_000e18);
        handler.stake(0, 1_000e18);
        handler.stake(1, 500e18);
        handler.warp(1 days);
        handler.claim(0);
        handler.transferShares(1, 2, 100e18);
        handler.warp(2 days);
        handler.flashStake(3, 1e18);
        handler.unstake(1, 50e18);
        handler.warp(10 days);
        handler.claim(2);
    }

    // 1. sum(claimable) <= rewards funded, and the contract holds what it owes.
    function invariant_claimableNeverExceedsFunding() public view {
        uint256 outstanding;
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            address a = handler.actorAt(i);
            outstanding += staking.earned(a) + handler.ghostClaimed(a);
        }
        assertLe(outstanding, handler.ghostFunded() + DUST, "rewards owed exceed rewards funded");

        uint256 custody = rewardToken.balanceOf(address(staking)) + staking.totalClaimed();
        assertApproxEqAbs(custody, handler.ghostFunded(), DUST, "reward custody != funded");
    }

    // 2. Every account's accrued reward matches an independent reference integral
    //    of balance * d(rewardPerToken). This is the reward-debt consistency check
    //    across stake / unstake / transfer.
    function invariant_rewardDebtMatchesReferenceAccrual() public view {
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            address a = handler.actorAt(i);
            uint256 contractSays = staking.earned(a) + handler.ghostClaimed(a);
            uint256 referenceValue = handler.ghostAccrued(a);
            assertApproxEqAbs(contractSays, referenceValue, DUST, "reward debt drifted from the reference accrual");
        }
    }

    // 3. No reward inflation via flash stake: staking and claiming inside one block
    //    from a clean account must pay nothing.
    function invariant_noFlashStakeInflation() public view {
        assertEq(handler.flashRewards(), 0, "same-block stake + claim paid a reward");
        assertGt(handler.flashProbes(), 0, "flash-stake path was never exercised");
    }

    // 4. Share accounting integrity.
    function invariant_shareSupplyMatchesBalances() public view {
        uint256 sum;
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            sum += staking.balanceOf(handler.actorAt(i));
        }
        assertEq(staking.totalSupply(), sum, "totalSupply != sum of staker balances");
    }

    function invariant_handlerExercisedEveryPath() public view {
        assertGt(handler.stakeCalls(), 0, "stake never succeeded");
        assertGt(handler.unstakeCalls(), 0, "withdraw never succeeded");
        assertGt(handler.claimCalls(), 0, "claim never paid");
        assertGt(handler.transferCalls(), 0, "share transfer never succeeded");
        assertGt(handler.fundingRounds(), 0, "rewards never funded");
        assertGt(handler.warps(), 0, "time never advanced");
    }
}
