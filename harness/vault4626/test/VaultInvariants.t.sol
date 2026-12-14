// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockERC4626} from "../src/MockERC4626.sol";
import {FeeOnTransferERC20} from "../src/FeeOnTransferERC20.sol";
import {VaultHandler} from "./handler/VaultHandler.sol";

contract VaultInvariantsTest is Test {
    uint256 internal constant WAD = 1e18;

    FeeOnTransferERC20 asset;
    MockERC4626 vault;
    VaultHandler handler;

    address[] internal actors;
    address internal yieldSource = address(0xF00D);
    address internal feeRecipient = address(0xFEE);
    address internal lossSink = address(0xDEAD);

    function setUp() public {
        asset = new FeeOnTransferERC20("USD Coin", "USDC", 18, address(0xFEED));
        // 10 bps entry fee (shares), 10 bps exit fee (assets): the declared
        // maximum single-transaction share-price move.
        vault = new MockERC4626(asset, "Mock Vault", "mvUSDC", 10, 10, feeRecipient, lossSink);

        for (uint256 i = 0; i < 4; i++) {
            address a = address(uint160(0xA000 + i));
            actors.push(a);
            asset.mint(a, 1e27);
        }
        asset.mint(yieldSource, 1e27);

        handler = new VaultHandler(vault, actors, yieldSource);
        targetContract(address(handler));

        // Seed: every binding must succeed at least once before fuzzing starts.
        handler.deposit(0, 1_000e18);
        handler.donate(50e18);
        handler.mint(1, 100e18);
        handler.transferShares(2, 3, 0);
        handler.setTokenFee(100); // 1% fee-on-transfer on
        handler.deposit(2, 250e18);
        handler.setTokenFee(0);
        handler.redeem(1, 10e18);
        handler.withdraw(0, 10e18);
        handler.simulateLoss(5e18);
        handler.deposit(3, 1);
    }

    function _pps() internal view returns (uint256) {
        uint256 supply = vault.totalSupply();
        if (supply == 0) return WAD;
        return (vault.totalAssets() * WAD) / supply;
    }

    // 1. Share price never falls, except by the loss this run declared.
    function invariant_sharePriceMonotonicExceptDeclaredLoss() public view {
        uint256 pps = _pps();
        assertGe(
            pps + handler.ghostLossBudget(),
            handler.ghostPpsHighWater(),
            "share price fell faster than the declared loss budget"
        );
    }

    // 2. convertToAssets(totalSupply) == totalAssets
    function invariant_convertTotalSupplyIsTotalAssets() public view {
        if (vault.totalSupply() == 0) {
            assertEq(vault.totalAssets(), 0, "assets without shares");
            return;
        }
        assertEq(vault.convertToAssets(vault.totalSupply()), vault.totalAssets(), "convertToAssets(S) != totalAssets");
    }

    // 3. A single transaction may not move the share price beyond the declared fee
    //    (plus yield the handler explicitly accounted for). This is the band the
    //    handler opened before the call and the invariant closes over.
    function invariant_noSingleTxMoveBeyondFee() public view {
        uint256 pps = _pps();
        assertGe(pps, handler.ghostPpsFloor(), "pps dropped past the fee band in one call");
        assertLe(pps, handler.ghostPpsCeil(), "pps rose past the fee band in one call");
    }

    // 4. Every outstanding claim is backed by assets in the vault.
    function invariant_claimsAreFullyBacked() public view {
        uint256 supply = vault.totalSupply();
        if (supply == 0) return;
        uint256 claims;
        uint256 n = handler.actorCount();
        for (uint256 i = 0; i < n; i++) {
            claims += vault.convertToAssets(vault.balanceOf(handler.actorAt(i)));
        }
        claims += vault.convertToAssets(vault.balanceOf(vault.feeRecipient()));
        assertLe(claims, vault.totalAssets(), "sum of share claims exceeds vault assets");
        assertEq(vault.totalAssets(), asset.balanceOf(address(vault)), "totalAssets is not the balance");
    }

    function invariant_handlerExercisedEveryPath() public view {
        assertGt(handler.depositCalls(), 0, "deposit never succeeded");
        assertGt(handler.mintCalls(), 0, "mint never succeeded");
        assertGt(handler.withdrawCalls(), 0, "withdraw never succeeded");
        assertGt(handler.redeemCalls(), 0, "redeem never succeeded");
        assertGt(handler.shareTransfers(), 0, "share transfer never succeeded");
        assertGt(handler.donations(), 0, "donation never happened");
        assertGt(handler.losses() + handler.ghostLossBudget(), 0, "loss never declared");
        assertGt(handler.feeToggles(), 0, "token fee never toggled");
    }
}
