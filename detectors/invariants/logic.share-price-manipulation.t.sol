// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Vault whose pricePerShare is a live ratio: donation moves it, harvest is a step function.
contract PriceVaultStub {
    uint256 public totalShares;
    uint256 public totalAssetsAmount;
    mapping(address => uint256) public shares;

    function pricePerShare() public view returns (uint256) {
        if (totalShares == 0) return 1e18;
        return (totalAssetsAmount * 1e18) / totalShares;
    }

    function deposit(uint256 assets) external returns (uint256 s) {
        s = totalShares == 0 ? assets : (assets * totalShares) / totalAssetsAmount;
        totalAssetsAmount += assets;
        totalShares += s;
        shares[msg.sender] += s;
    }

    function transferFromMock(address from, address to, uint256 a) external {
        shares[from] -= a;
        shares[to] += a;
    }

    // fees are realised here only
    function harvest(uint256 feeIncome) external {
        totalAssetsAmount += feeIncome;
    }
}

/// Lending market that values the vault share as collateral by reading pricePerShare.
contract ConsumerStub {
    PriceVaultStub public vault;
    mapping(address => uint256) public collateralShares;
    mapping(address => uint256) public debt;

    constructor(PriceVaultStub v) { vault = v; }

    function depositCollateral(uint256 s) external {
        vault.transferFromMock(msg.sender, address(this), s);
        collateralShares[msg.sender] += s;
    }

    function collateralValue(address who) public view returns (uint256) {
        return (collateralShares[who] * vault.pricePerShare()) / 1e18; // BUG SHAPE
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= collateralValue(msg.sender) * 80 / 100, "over");
        debt[msg.sender] += amt;
    }
}

contract SharePriceHandler is Test {
    PriceVaultStub public vault;
    ConsumerStub public market;
    uint256 public donation;

    constructor(PriceVaultStub v, ConsumerStub m) { vault = v; market = m; }

    /// Scenario: post a small amount of LP as collateral, then realise a fee/donation spike in the
    /// vault's share price and borrow against the inflated value in the same transaction.
    function inflateAndBorrow(uint256 d) public {
        d = bound(d, 1e18, 1e24);
        vault.deposit(1e18);
        market.depositCollateral(1e18);
        vault.harvest(d); // donation / fee spike -> pricePerShare up
        market.borrow((market.collateralValue(address(this)) * 80) / 100);
    }
}

contract SharePriceInvariantTest is Test {
    PriceVaultStub vault;
    ConsumerStub market;
    SharePriceHandler handler;

    function setUp() public {
        vault = new PriceVaultStub();
        market = new ConsumerStub(vault);
        handler = new SharePriceHandler(vault, market);
        targetContract(address(handler));
    }

    /// Debt must never exceed the shares' realisable value.
    function invariant_debt_covered_by_redeemable_value() public view {
        assertEq(market.debt(address(handler)), 0, "borrowed against a manipulated share price");
    }
}
