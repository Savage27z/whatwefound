// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";
import {TriPool} from "./TriPool.sol";
import {LPOracle} from "./LPOracle.sol";

/// @notice Lends the pool's A leg against LP collateral.
contract Market {
    uint256 public constant LTV = 7e17;
    uint256 public constant RATE = 1e18;

    IToken public immutable asset;
    TriPool public immutable pool;
    LPOracle public immutable oracle;
    address public immutable admin;

    uint256 public totalSupplied;
    uint256 public totalDebt;

    mapping(address => uint256) public supplied;
    mapping(address => uint256) public collateral;
    mapping(address => uint256) public debt;

    constructor(IToken _asset, TriPool _pool, LPOracle _oracle) {
        asset = _asset;
        pool = _pool;
        oracle = _oracle;
        admin = msg.sender;
    }

    function supply(uint256 amount) external {
        asset.transferFrom(msg.sender, address(this), amount);
        supplied[msg.sender] += amount;
        totalSupplied += amount;
    }

    function withdrawSupply(uint256 amount) external {
        require(supplied[msg.sender] >= amount, "supply");
        supplied[msg.sender] -= amount;
        totalSupplied -= amount;
        asset.transfer(msg.sender, amount);
    }

    function depositCollateral(uint256 lp) external {
        pool.transferFrom(msg.sender, address(this), lp);
        collateral[msg.sender] += lp;
    }

    /// @notice Collateral only leaves the market while the rest of the position
    ///         still covers the debt: the check runs on the post-debit position,
    ///         so the LP that backs a borrow cannot be walked off with.
    function withdrawCollateral(uint256 lp) external {
        require(collateral[msg.sender] >= lp, "collateral");
        collateral[msg.sender] -= lp;
        pool.transfer(msg.sender, lp);
        require(debt[msg.sender] <= (collateralValue(msg.sender) * LTV) / RATE, "undercollateralised");
    }

    function collateralValue(address who) public view returns (uint256) {
        return (collateral[who] * oracle.price()) / RATE;
    }

    function debtValue(address who) public view returns (uint256) {
        return debt[who];
    }

    function borrowCapacity(address who) public view returns (uint256) {
        uint256 cap = (collateralValue(who) * LTV) / RATE;
        return cap > debt[who] ? cap - debt[who] : 0;
    }

    function borrow(uint256 amount) external {
        require(amount <= borrowCapacity(msg.sender), "undercollateralised");
        require(asset.balanceOf(address(this)) >= amount, "liquidity");
        debt[msg.sender] += amount;
        totalDebt += amount;
        asset.transfer(msg.sender, amount);
    }

    function repay(uint256 amount) external {
        if (amount > debt[msg.sender]) amount = debt[msg.sender];
        asset.transferFrom(msg.sender, address(this), amount);
        debt[msg.sender] -= amount;
        totalDebt -= amount;
    }
}
