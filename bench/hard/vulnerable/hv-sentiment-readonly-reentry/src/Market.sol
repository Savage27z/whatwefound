// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";
import {StablePool} from "./StablePool.sol";
import {BPTOracle} from "./BPTOracle.sol";

/// @notice Lends a stablecoin against LP shares.
contract Market {
    uint256 public constant LTV = 7e17;
    uint256 public constant RATE = 1e18;

    IToken public immutable stable;
    StablePool public immutable pool;
    BPTOracle public immutable oracle;
    address public immutable admin;

    uint256 public totalSupplied;
    uint256 public totalDebt;

    mapping(address => uint256) public supplied;
    mapping(address => uint256) public collateral;
    mapping(address => uint256) public debt;

    event Supply(address indexed who, uint256 amount);
    event Collateral(address indexed who, uint256 amount);
    event Borrow(address indexed who, uint256 amount);

    constructor(IToken _stable, StablePool _pool, BPTOracle _oracle) {
        stable = _stable;
        pool = _pool;
        oracle = _oracle;
        admin = msg.sender;
    }

    function supply(uint256 amount) external {
        stable.transferFrom(msg.sender, address(this), amount);
        supplied[msg.sender] += amount;
        totalSupplied += amount;
        emit Supply(msg.sender, amount);
    }

    function withdrawSupply(uint256 amount) external {
        require(supplied[msg.sender] >= amount, "supply");
        supplied[msg.sender] -= amount;
        totalSupplied -= amount;
        stable.transfer(msg.sender, amount);
    }

    function depositCollateral(uint256 lp) external {
        pool.transferFrom(msg.sender, address(this), lp);
        collateral[msg.sender] += lp;
        emit Collateral(msg.sender, lp);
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
        require(stable.balanceOf(address(this)) >= amount, "liquidity");
        debt[msg.sender] += amount;
        totalDebt += amount;
        stable.transfer(msg.sender, amount);
        emit Borrow(msg.sender, amount);
    }

    function repay(uint256 amount) external {
        if (amount > debt[msg.sender]) amount = debt[msg.sender];
        stable.transferFrom(msg.sender, address(this), amount);
        debt[msg.sender] -= amount;
        totalDebt -= amount;
    }
}
