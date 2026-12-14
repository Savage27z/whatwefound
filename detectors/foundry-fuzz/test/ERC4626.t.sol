// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {VaultBase, VaultRed, VaultGreen} from "../src/ERC4626Vault.sol";

contract VaultHandler is Test {
    VaultBase public vault;

    constructor(VaultBase v) {
        vault = v;
    }

    function attack(uint256 donation, uint256 victimAmount) public {
        vault.attack(donation % 1e27, victimAmount % 1e27);
    }
}

contract ERC4626RedTest is Test {
    VaultRed vault;
    VaultHandler handler;

    function setUp() public {
        vault = new VaultRed();
        handler = new VaultHandler(vault);
        targetContract(address(handler));
    }

    /// No sequence of donations lets the first depositor come out ahead.
    function invariant_attacker_no_profit() public view {
        assertLe(vault.lastProfit(), 1, "first-depositor attack profitable");
    }
}

contract ERC4626GreenTest is Test {
    VaultGreen vault;
    VaultHandler handler;

    function setUp() public {
        vault = new VaultGreen();
        handler = new VaultHandler(vault);
        targetContract(address(handler));
    }

    function invariant_attacker_no_profit() public view {
        assertLe(vault.lastProfit(), 1, "first-depositor attack profitable");
    }
}
