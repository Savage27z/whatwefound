// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./RateModel.sol";
import {RateModel} from "./RateModel.sol";
import {PriceOracle} from "./PriceOracle.sol";

/// @notice Isolated pool. Suppliers hold scaled balances against a global
///         liquidity index; the index is what translates a scaled balance into
///         a claim on the pool. Interest is folded into the index lazily, and
///         the index is the only intermediate used by the accounting paths.
contract LendingMarket {
    uint256 public constant RAY = 1e27;

    IToken public immutable asset;
    RateModel public immutable model;
    PriceOracle public immutable oracle;
    address public immutable admin;

    uint256 public liquidityIndex;
    uint256 public lastAccrual;
    uint256 public totalScaled;
    uint256 public totalBorrows;

    mapping(address => uint256) public scaledBalanceOf;
    mapping(address => uint256) public scaledDebtOf;
    mapping(address => uint256) public collateralOf;

    event Deposit(address indexed who, uint256 amount, uint256 scaled);
    event Withdraw(address indexed who, uint256 amount, uint256 scaled);
    event Borrow(address indexed who, uint256 amount);

    modifier onlyAdmin() {
        require(msg.sender == admin, "not admin");
        _;
    }

    constructor(IToken _asset, RateModel _model, PriceOracle _oracle, uint256 initialIndex) {
        asset = _asset;
        model = _model;
        oracle = _oracle;
        admin = msg.sender;
        liquidityIndex = initialIndex;
        lastAccrual = block.timestamp;
    }

    function cash() public view returns (uint256) {
        return asset.balanceOf(address(this));
    }

    /// @notice Scaled balance denominated in underlying at the current index.
    function balanceOf(address who) public view returns (uint256) {
        return (scaledBalanceOf[who] * liquidityIndex) / RAY;
    }

    function accrue() public {
        uint256 dt = block.timestamp - lastAccrual;
        if (dt == 0) return;
        uint256 rate = model.ratePerSecond(cash(), totalBorrows);
        if (rate == 0) {
            lastAccrual = block.timestamp;
            return;
        }
        uint256 growth = rate * dt;
        uint256 next = (liquidityIndex * (RAY + growth)) / RAY;
        if (totalBorrows != 0) {
            totalBorrows = (totalBorrows * next) / liquidityIndex;
        }
        liquidityIndex = next;
        lastAccrual = block.timestamp;
    }

    /// @notice Import of the supply book carried over from the previous
    ///         deployment. Runs once, at listing time, before the market opens.
    function importSupplyBook(uint256 cashIn, uint256 scaledSupply, uint256 index)
        external
        onlyAdmin
    {
        require(totalScaled == 0, "imported");
        asset.transferFrom(msg.sender, address(this), cashIn);
        totalScaled = scaledSupply;
        scaledBalanceOf[msg.sender] = scaledSupply;
        liquidityIndex = index;
        lastAccrual = block.timestamp;
    }

    function deposit(uint256 amount) external {
        accrue();
        uint256 scaled = (amount * RAY) / liquidityIndex;
        require(scaled != 0, "dust");
        asset.transferFrom(msg.sender, address(this), amount);
        scaledBalanceOf[msg.sender] += scaled;
        totalScaled += scaled;
        emit Deposit(msg.sender, amount, scaled);
    }

    /// @notice Scaled amount consumed by a withdrawal of `amount` underlying.
    function scaledForWithdraw(uint256 amount) public view returns (uint256) {
        unchecked {
            uint256 n = amount * RAY;
            return (n + liquidityIndex - 1) / liquidityIndex;
        }
    }

    function withdraw(uint256 amount) external {
        accrue();
        uint256 scaled = scaledForWithdraw(amount);
        require(scaledBalanceOf[msg.sender] >= scaled, "balance");
        require(cash() >= amount, "liquidity");
        scaledBalanceOf[msg.sender] -= scaled;
        totalScaled -= scaled;
        asset.transfer(msg.sender, amount);
        emit Withdraw(msg.sender, amount, scaled);
    }

    function depositCollateral(uint256 amount) external {
        asset.transferFrom(msg.sender, address(this), amount);
        collateralOf[msg.sender] += amount;
    }

    /// @notice Scaled amount issued by a borrow of `amount` underlying. The
    ///         conversion rounds up, so a borrow is always booked against the
    ///         borrower: at a coarse index a floor would round a whole borrow to
    ///         zero scaled wei and lend it for free.
    function scaledForBorrow(uint256 amount) public view returns (uint256) {
        unchecked {
            uint256 n = amount * RAY;
            return (n + liquidityIndex - 1) / liquidityIndex;
        }
    }

    function borrow(uint256 amount) external {
        accrue();
        uint256 scaled = scaledForBorrow(amount);
        uint256 booked = (scaled * liquidityIndex) / RAY;
        uint256 posted = collateralOf[msg.sender];
        uint256 capacity = (oracle.valueOf(address(asset), posted) * 8) / 10;
        uint256 debt = (scaledDebtOf[msg.sender] * liquidityIndex) / RAY + booked;
        require(oracle.valueOf(address(asset), debt) <= capacity, "undercollateralised");
        require(cash() >= amount, "liquidity");
        scaledDebtOf[msg.sender] += scaled;
        totalBorrows += booked;
        asset.transfer(msg.sender, amount);
        emit Borrow(msg.sender, amount);
    }

    /// @notice Repayment is booked in the same unit the borrow was: a full
    ///         repayment clears the whole scaled debt, and a partial one clears
    ///         only the scaled wei it actually pays for, so the aggregate never
    ///         runs ahead of what has been repaid.
    function repay(uint256 amount) external {
        accrue();
        uint256 held = scaledDebtOf[msg.sender];
        uint256 debt = (held * liquidityIndex) / RAY;
        if (amount > debt) amount = debt;
        asset.transferFrom(msg.sender, address(this), amount);
        uint256 scaled = amount == debt ? held : (amount * RAY) / liquidityIndex;
        if (scaled > held) scaled = held;
        scaledDebtOf[msg.sender] -= scaled;
        uint256 cleared = (scaled * liquidityIndex) / RAY;
        totalBorrows = cleared < totalBorrows ? totalBorrows - cleared : 0;
    }
}
