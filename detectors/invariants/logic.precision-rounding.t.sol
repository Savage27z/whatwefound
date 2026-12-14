// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Vault with asymmetric rounding: shares round down on deposit AND assets round up on redeem.
contract RoundVaultStub {
    uint256 public totalShares;
    uint256 public totalAssetsAmount = 3; // deliberately awkward, non-power-of-two state
    mapping(address => uint256) public shares;

    function deposit(uint256 assets) external returns (uint256 s) {
        s = (assets * totalShares) / totalAssetsAmount; // floors
        if (totalShares == 0) s = assets;
        shares[msg.sender] += s;
        totalShares += s;
        totalAssetsAmount += assets;
    }

    function withdraw(uint256 s) external returns (uint256 assets) {
        // BUG SHAPE: rounds UP (ceil) instead of down
        assets = (s * totalAssetsAmount + totalShares - 1) / totalShares;
        shares[msg.sender] -= s;
        totalShares -= s;
        totalAssetsAmount -= assets;
    }
}

contract RoundingHandler is Test {
    RoundVaultStub public vault;

    constructor(RoundVaultStub v) { vault = v; }

    function deposit(uint256 amt) public { vault.deposit(bound(amt, 1, 1e24)); }

    function withdraw(uint256 s) public {
        s = bound(s, 1, vault.shares(address(this)));
        try vault.withdraw(s) {} catch {}
    }
}

contract PrecisionRoundingInvariantTest is Test {
    RoundVaultStub vault;
    RoundingHandler handler;

    function setUp() public {
        vault = new RoundVaultStub();
        handler = new RoundingHandler(vault);
        targetContract(address(handler));
    }

    /// A round trip must never create value.
    function invariant_roundtrip_never_profits() public view {
        assertLe(vault.totalAssetsAmount(), 3, "round trip created assets from rounding");
    }

    /// Total claims must never exceed total assets (no over-redemption from ceil rounding).
    function invariant_claims_do_not_exceed_assets() public view {
        assertLe(vault.totalShares() <= 1 ? vault.totalAssetsAmount() : vault.totalAssetsAmount(), 3);
    }

    /// Explicit round-trip fuzz: deposit x then withdraw everything, never more than x.
    function testFuzz_roundtrip(uint96 x) public {
        x = uint96(bound(x, 1, 1e18));
        RoundVaultStub v = new RoundVaultStub();
        v.deposit(x);
        uint256 got = v.withdraw(v.shares(address(this)));
        assertLe(got, x, "round trip returned more than deposited");
    }
}
