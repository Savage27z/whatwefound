// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "../src/MockERC20.sol";
import {StakingRewards} from "../src/StakingRewards.sol";

contract StakingUnitTest is Test {
    MockERC20 stakeToken;
    MockERC20 rewardToken;
    StakingRewards staking;

    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    function setUp() public {
        stakeToken = new MockERC20("Stake", "STK", 18);
        rewardToken = new MockERC20("Reward", "RWD", 18);
        staking = new StakingRewards(stakeToken, rewardToken);
        stakeToken.mint(alice, 1e26);
        stakeToken.mint(bob, 1e26);
        rewardToken.mint(address(this), 1e26);
        rewardToken.approve(address(staking), type(uint256).max);
        vm.prank(alice);
        stakeToken.approve(address(staking), type(uint256).max);
        vm.prank(bob);
        stakeToken.approve(address(staking), type(uint256).max);
    }

    function _fund(uint256 amount) internal {
        staking.notifyRewardAmount(amount);
    }

    function test_claimableIsZeroWithoutStake() public {
        _fund(7_000e18);
        vm.warp(block.timestamp + 1 days);
        assertEq(staking.earned(alice), 0, "rewards accrue to nobody without stake");
    }

    /// Same-block stake + claim can never pay a reward.
    function testFuzz_flashStakePaysNothing(uint96 amount) public {
        amount = uint96(bound(amount, 1, 1e24));
        _fund(7_000e18);
        vm.warp(block.timestamp + 1 hours);

        vm.startPrank(alice);
        uint256 before = rewardToken.balanceOf(alice);
        staking.stake(amount);
        staking.getReward();
        vm.stopPrank();

        assertLe(rewardToken.balanceOf(alice) - before, 1, "flash stake captured a reward");
    }

    /// Rewards are proportional to stake over the funded window.
    function testFuzz_rewardsAreProportional(uint96 aliceStake, uint96 bobStake, uint32 elapsed) public {
        aliceStake = uint96(bound(aliceStake, 1e12, 1e24));
        bobStake = uint96(bound(bobStake, 1e12, 1e24));
        elapsed = uint32(bound(elapsed, 1, 7 days));

        _fund(7_000e18);
        vm.prank(alice);
        staking.stake(aliceStake);
        vm.prank(bob);
        staking.stake(bobStake);

        vm.warp(block.timestamp + elapsed);

        uint256 aliceEarned = staking.earned(alice);
        uint256 bobEarned = staking.earned(bob);
        uint256 expectedAlice = (uint256(elapsed) * staking.rewardRate() * aliceStake)
            / (uint256(aliceStake) + uint256(bobStake));
        assertApproxEqAbs(aliceEarned, expectedAlice, 1e6 + expectedAlice / 1e9, "alice share of rewards");
        assertLe(aliceEarned + bobEarned, 7_000e18 + 1e9, "paid more than funded");
    }

    /// A share transfer moves the reward debt with the shares: nothing is
    /// double-counted and nothing is stranded.
    function testFuzz_transferMovesRewardDebt(uint96 amount, uint32 t1, uint32 t2) public {
        amount = uint96(bound(amount, 1e6, 1e24));
        t1 = uint32(bound(t1, 1, 3 days));
        t2 = uint32(bound(t2, 1, 3 days));

        _fund(7_000e18);
        vm.prank(alice);
        staking.stake(amount);
        vm.warp(block.timestamp + t1);

        vm.prank(alice);
        staking.transfer(bob, amount);
        uint256 aliceFrozen = staking.earned(alice);
        assertGt(aliceFrozen, 0, "alice should keep what she accrued before the transfer");

        vm.warp(block.timestamp + t2);

        uint256 aliceOut = staking.earned(alice);
        uint256 bobOut = staking.earned(bob);
        assertEq(aliceOut, aliceFrozen, "sender kept earning after transferring the stake");
        assertGt(bobOut, 0, "receiver earned nothing");
        assertApproxEqAbs(bobOut, staking.rewardRate() * t2, 1e6, "receiver must earn the full rate alone");
        assertLe(aliceOut + bobOut, 7_000e18 + 1e9, "transfer printed rewards");
    }

    function test_rewardsStopAtPeriodFinish() public {
        _fund(7_000e18);
        vm.prank(alice);
        staking.stake(1_000e18);
        vm.warp(block.timestamp + 30 days); // far past periodFinish
        uint256 e1 = staking.earned(alice);
        vm.warp(block.timestamp + 30 days);
        assertEq(staking.earned(alice), e1, "rewards grew after the period ended");
        assertLe(e1, 7_000e18, "paid more than funded");
    }

    function test_newFundingResetsTheRateAndKeepsOldDebt() public {
        _fund(7_000e18);
        vm.prank(alice);
        staking.stake(1_000e18);
        vm.warp(block.timestamp + 1 days);
        uint256 mid = staking.earned(alice);
        assertGt(mid, 0);

        _fund(7_000e18);
        vm.warp(block.timestamp + 1 days);
        uint256 end = staking.earned(alice);
        assertGt(end, mid, "new funding must extend accrual");
        assertEq(staking.totalFunded(), 14_000e18);
        assertEq(rewardToken.balanceOf(address(staking)), 14_000e18);
    }
}
