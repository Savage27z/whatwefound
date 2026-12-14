// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";

/// @notice Generic attack-test scaffold. Copy, fill the CONFIG block, then write the attack.
///         Every assertion must be about value that moved, not about a call returning true.
contract AttackTemplate is Test {
    // ---------------------------- CONFIG ----------------------------
    // Deployed addresses, discovered from the target's docs / deployment artifacts.
    address internal constant TARGET   = address(0); // victim protocol entry point
    address internal constant TOKEN    = address(0); // asset whose theft you will prove
    uint256 internal FORK_BLOCK;                     // pin it: attacks do not reproduce on moving state

    // Actors
    address internal attacker;
    address internal victim;   // a real user position, if the attack needs one
    address internal honest;   // unrelated third party, to prove impact is not self-inflicted

    // Pool of capital the attacker may not own
    address internal constant WHALE = address(0);

    function setUp() public {
        vm.createSelectFork(vm.envString("RPC_URL"), FORK_BLOCK);
        attacker = makeAddr("attacker");
        victim = makeAddr("victim");
        honest = makeAddr("honest");
    }

    // ---------------------------- PROOF ----------------------------
    function testExploit() public {
        uint256 beforeAttacker = IERC20(TOKEN).balanceOf(attacker);
        uint256 beforeProtocol = IERC20(TOKEN).balanceOf(TARGET);

        vm.startPrank(attacker);

        // 1. acquire the capability (flash loan / donation / governance / role)
        // 2. move the state the protocol trusts (price, reserves, exchange rate, accounting)
        // 3. extract value through the legitimate entry point
        // 4. repeat once to prove the primitive, not a one-off

        vm.stopPrank();

        uint256 gained = IERC20(TOKEN).balanceOf(attacker) - beforeAttacker;
        uint256 drained = beforeProtocol - IERC20(TOKEN).balanceOf(TARGET);

        console2.log("attacker gained", gained);
        console2.log("protocol lost  ", drained);

        assertGt(gained, 0, "no profit: not a finding");
        // Impact assertion: the loss is the protocol's (or another user's), not the attacker's own funds.
        assertGe(drained, gained / 2, "loss must be borne by the protocol");
    }

    // ---------------------------- INVARIANT (adapt to protocol) ----------------------------
    // Wire protocol state into a handler and assert after random call sequences:
    //
    // function invariant_solvency() public view {
    //     assertGe(tokenBalanceOfVault(), sumOfUserClaims(), "insolvent: claims exceed assets");
    // }
    //
    // function invariant_sharePriceMonotonic() public view {
    //     assertGe(vault.convertToAssets(1e18), lastSharePrice, "share price manipulable");
    // }
}

interface IERC20 {
    function balanceOf(address) external view returns (uint256);
}
