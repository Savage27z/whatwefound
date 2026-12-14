// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

contract FeeToken {
    mapping(address => uint256) public balanceOf;
    uint256 public feeBps = 500; // 5%

    function setFee(uint256 b) external { feeBps = b; }
    function mint(address to, uint256 a) external { balanceOf[to] += a; }

    function transferFrom(address from, address to, uint256 a) external returns (bool) {
        uint256 fee = (a * feeBps) / 10_000;
        balanceOf[from] -= a;
        balanceOf[to] += a - fee;
        return true;
    }

    function transfer(address to, uint256 a) external returns (bool) {
        uint256 fee = (a * feeBps) / 10_000;
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a - fee;
        return true;
    }
}

/// Credits the nominal amount rather than the received amount.
contract VaultStub {
    FeeToken public token;
    uint256 public totalDeposited;
    mapping(address => uint256) public balance;

    constructor(FeeToken t) { token = t; }

    // BUG SHAPE: no balance delta
    function deposit(uint256 amt) external {
        require(token.transferFrom(msg.sender, address(this), amt), "transfer failed");
        balance[msg.sender] += amt;
        totalDeposited += amt;
    }

    function withdraw(uint256 amt) external {
        require(balance[msg.sender] >= amt, "insufficient");
        balance[msg.sender] -= amt;
        totalDeposited -= amt;
        token.transfer(msg.sender, amt);
    }
}

contract FotHandler is Test {
    VaultStub public vault;
    FeeToken public token;

    constructor(VaultStub v, FeeToken t) { vault = v; token = t; }

    function deposit(uint256 amt) public {
        amt = bound(amt, 1e6, 1e24);
        token.mint(address(this), amt);
        vault.deposit(amt);
    }

    function withdraw(uint256 amt) public {
        amt = bound(amt, 0, vault.balance(address(this)));
        vault.withdraw(amt);
    }
}

contract FeeOnTransferInvariantTest is Test {
    VaultStub vault;
    FeeToken token;
    FotHandler handler;

    function setUp() public {
        token = new FeeToken();
        vault = new VaultStub(token);
        handler = new FotHandler(vault, token);
        targetContract(address(handler));
    }

    /// Claims must be backed by tokens the vault actually holds.
    function invariant_claims_backed_by_balance() public view {
        assertLe(vault.totalDeposited(), token.balanceOf(address(vault)), "claims exceed holdings");
    }
}
