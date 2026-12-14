// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// A token that pretends to fail: returns false and moves nothing.
contract LyingToken {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function transfer(address, uint256) external pure returns (bool) { return false; }
    function transferFrom(address, address, uint256) external pure returns (bool) { return false; }
}

/// Vault that credits deposits without checking transferFrom's return value.
contract VaultStub {
    LyingToken public token;
    mapping(address => uint256) public balance;
    uint256 public totalDeposited;

    constructor(LyingToken t) { token = t; }

    // BUG SHAPE: return value discarded
    function deposit(uint256 amt) external {
        token.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
        totalDeposited += amt;
    }

    function withdraw(uint256 amt) external {
        require(balance[msg.sender] >= amt, "insufficient");
        balance[msg.sender] -= amt;
        token.transfer(msg.sender, amt); // also unchecked on the way out
    }
}

contract UncheckedHandler is Test {
    VaultStub public vault;
    LyingToken public token;

    constructor(VaultStub v, LyingToken t) { vault = v; token = t; }

    function deposit(uint256 amt) public {
        amt = bound(amt, 1, 1e24);
        vault.deposit(amt);
    }

    function withdraw(uint256 amt) public {
        amt = bound(amt, 0, vault.balance(address(this)));
        try vault.withdraw(amt) {} catch {}
    }
}

contract UncheckedReturnInvariantTest is Test {
    VaultStub vault;
    LyingToken token;
    UncheckedHandler handler;

    function setUp() public {
        token = new LyingToken();
        vault = new VaultStub(token);
        handler = new UncheckedHandler(vault, token);
        targetContract(address(handler));
    }

    /// Accounting must never exceed real holdings.
    function invariant_accounting_backed_by_tokens() public view {
        assertLe(vault.totalDeposited(), token.balanceOf(address(vault)), "credited deposits without tokens");
    }
}
