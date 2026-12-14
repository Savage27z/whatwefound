// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

contract MockERC20 {
    mapping(address => uint256) public balanceOf;

    function mint(address to, uint256 a) external {
        balanceOf[to] += a;
    }

    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a;
        balanceOf[to] += a;
        return true;
    }

    function transferFromMock(address from, address to, uint256 a) external {
        balanceOf[from] -= a;
        balanceOf[to] += a;
    }
}

/// Vault with the classic donation inflation bug: assets = balanceOf(this), floor division.
contract VaultStub {
    MockERC20 public immutable asset;
    mapping(address => uint256) public sharesOf;
    uint256 public totalShares;
    uint256 public totalDeposited;

    constructor(MockERC20 a) {
        asset = a;
    }

    function totalAssets() public view returns (uint256) {
        return asset.balanceOf(address(this));
    }

    function previewDeposit(uint256 assets) public view returns (uint256) {
        if (totalShares == 0) return assets;
        return (assets * totalShares) / totalAssets(); // BUG SHAPE: floors to zero
    }

    function deposit(uint256 assets, address to) external returns (uint256 shares) {
        shares = previewDeposit(assets);
        asset.transferFromMock(msg.sender, address(this), assets);
        sharesOf[to] += shares;
        totalShares += shares;
        totalDeposited += assets;
    }

    function redeem(uint256 shares, address to) external returns (uint256 assets) {
        assets = (shares * totalAssets()) / totalShares;
        sharesOf[msg.sender] -= shares;
        totalShares -= shares;
        asset.transfer(to, assets);
    }
}

contract InflationHandler is Test {
    VaultStub public vault;
    MockERC20 public asset;
    address public constant VICTIM = address(0xCAFE);
    uint256 public victimDeposit;

    constructor(VaultStub v, MockERC20 a) {
        vault = v;
        asset = a;
    }

    function setVictimDeposit(uint256 amt) public {
        victimDeposit = bound(amt, 1e6, 1e24);
    }

    /// Seed 1 wei, donate, then let the victim deposit: the donation is owned by the 1-share seeder.
    function inflation(uint256 donation) public {
        donation = bound(donation, 0, 1e24);
        asset.mint(address(this), 1 + donation);
        vault.deposit(1, address(this)); // 1 wei -> 1 share
        asset.transfer(address(vault), donation); // donation with no shares minted
        asset.mint(VICTIM, victimDeposit);
        vm.prank(VICTIM);
        vault.deposit(victimDeposit, VICTIM);
    }
}

contract InflationAttackInvariantTest is Test {
    MockERC20 asset;
    VaultStub vault;
    InflationHandler handler;

    function setUp() public {
        asset = new MockERC20();
        vault = new VaultStub(asset);
        handler = new InflationHandler(vault, asset);
        targetContract(address(handler));
    }

    /// Share claims must be backed by accounted deposits, not by tokens someone donated.
    function invariant_accounting_matches_holdings() public view {
        assertEq(asset.balanceOf(address(vault)), vault.totalDeposited(), "donation counted as assets");
    }

    /// A non-trivial deposit must always mint shares.
    function invariant_deposit_mints_shares() public view {
        assertGt(vault.sharesOf(address(0xCAFE)), 0, "victim deposit minted zero shares");
    }
}
