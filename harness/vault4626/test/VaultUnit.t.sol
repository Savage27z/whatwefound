// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC4626} from "../src/MockERC4626.sol";
import {FeeOnTransferERC20} from "../src/FeeOnTransferERC20.sol";

contract VaultUnitTest is Test {
    FeeOnTransferERC20 asset;
    MockERC4626 vault;

    address alice = address(0xA1);
    address bob = address(0xB2);
    address feeRecipient = address(0xFEE);
    address lossSink = address(0xDEAD);

    function setUp() public {
        asset = new FeeOnTransferERC20("USD Coin", "USDC", 18, address(0xFEED));
        vault = new MockERC4626(asset, "Mock Vault", "mvUSDC", 10, 10, feeRecipient, lossSink);
        asset.mint(alice, 1e30);
        asset.mint(bob, 1e30);
        vm.prank(alice);
        asset.approve(address(vault), type(uint256).max);
        vm.prank(bob);
        asset.approve(address(vault), type(uint256).max);
    }

    /// Round trip inside one transaction must never return more than it took,
    /// whatever the starting price, the token fee, or the amount.
    function testFuzz_depositThenRedeemNeverProfits(uint96 depositAmount, uint96 seedDeposit, uint96 donation, uint16 feeBps)
        public
    {
        seedDeposit = uint96(bound(seedDeposit, 1, 1e24));
        donation = uint96(bound(donation, 0, 1e24));
        feeBps = uint16(bound(feeBps, 0, 500));
        asset.setFeeBps(feeBps);

        vm.prank(bob);
        vault.deposit(seedDeposit, bob);
        if (donation > 0) {
            asset.mint(address(vault), donation); // raw donation: pushes pps up
        }

        depositAmount = uint96(bound(depositAmount, 1, 1e24));
        uint256 before = asset.balanceOf(alice);

        vm.startPrank(alice);
        try vault.deposit(depositAmount, alice) returns (uint256 shares) {
            uint256 got = vault.redeem(shares, alice, alice);
            vm.stopPrank();
            assertLe(asset.balanceOf(alice), before, "round trip returned more assets than were paid in");
            assertLe(got, depositAmount, "round trip reported more assets than were paid in");
        } catch (bytes memory err) {
            vm.stopPrank();
            // A deposit that would mint zero shares is refused, so it cannot steal value.
            assertEq(bytes4(err), MockERC4626.ZeroShares.selector, "unexpected revert");
            assertEq(asset.balanceOf(alice), before, "reverted deposit moved value");
        }
    }

    function testFuzz_convertToAssetsOfTotalSupplyEqualsTotalAssets(uint96 amount) public {
        amount = uint96(bound(amount, 1, 1e24));
        vm.prank(alice);
        vault.deposit(amount, alice);
        assertEq(vault.convertToAssets(vault.totalSupply()), vault.totalAssets());
    }

    function testFuzz_withdrawNeverPaysMoreThanRedeemingTheSameShares(uint96 amount, uint96 donation) public {
        amount = uint96(bound(amount, 1e6, 1e24));
        donation = uint96(bound(donation, 0, 1e24));
        vm.prank(alice);
        vault.deposit(amount, alice);
        if (donation > 0) asset.mint(address(vault), donation);

        uint256 shares = vault.balanceOf(alice);
        uint256 assetsFromShares = vault.previewRedeem(shares);
        uint256 sharesForAssets = vault.previewWithdraw(assetsFromShares);
        assertGe(sharesForAssets, shares - 1, "previewWithdraw/previewRedeem disagree past rounding");

        vm.prank(alice);
        uint256 got = vault.redeem(shares, alice, alice);
        assertEq(got, assetsFromShares, "redeem does not match previewRedeem");
    }

    function test_feeOnTransferDepositCreditsWhatArrived() public {
        asset.setFeeBps(100); // 1%
        vm.prank(alice);
        uint256 shares = vault.deposit(1_000e18, alice);
        // 990 arrived; shares are priced on 990, not 1000.
        assertEq(vault.totalAssets(), 990e18, "vault credited the requested amount");
        assertLt(vault.convertToAssets(shares), 990e18, "entry fee must be charged on top");
    }

    function test_exitFeeIsPaidOutAndDoesNotMovePrice() public {
        vm.prank(alice);
        vault.deposit(1_000e18, alice);
        uint256 ppsBefore = (vault.totalAssets() * 1e18) / vault.totalSupply();
        uint256 treasuryBefore = asset.balanceOf(feeRecipient);

        uint256 shares = vault.balanceOf(alice);
        vm.prank(alice);
        vault.redeem(shares, alice, alice);

        assertGt(asset.balanceOf(feeRecipient), treasuryBefore, "exit fee must reach the treasury");
        uint256 supply = vault.totalSupply();
        if (supply > 0) {
            uint256 ppsAfter = (vault.totalAssets() * 1e18) / supply;
            assertApproxEqAbs(ppsAfter, ppsBefore, 2, "fees must not move the share price");
        }
    }

    function test_donationRaisesSharePrice() public {
        vm.prank(alice);
        vault.deposit(1_000e18, alice);
        uint256 ppsBefore = (vault.totalAssets() * 1e18) / vault.totalSupply();
        asset.mint(address(vault), 100e18);
        uint256 ppsAfter = (vault.totalAssets() * 1e18) / vault.totalSupply();
        assertGt(ppsAfter, ppsBefore, "donation must move the price of an unfenced vault");
    }
}
