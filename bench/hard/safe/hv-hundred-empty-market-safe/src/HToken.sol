// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";

interface IComptroller {
    function borrowAllowed(address market, address borrower, uint256 amount) external returns (bool);
}

/// @notice Accounting token for one underlying. Balances are denominated in
///         hTokens; the exchange rate between hTokens and underlying is
///         derived from the market's cash plus outstanding borrows.
contract HToken {
    uint256 public constant RATE_SCALE = 1e18;

    IToken public immutable underlying;
    IComptroller public immutable comptroller;
    uint8 public immutable decimals;
    address public immutable admin;

    uint256 public totalSupply;
    uint256 public totalBorrows;
    uint256 public totalReserves;
    uint256 public totalCash;

    mapping(address => uint256) public balanceOf;
    mapping(address => uint256) public borrowBalance;

    event Mint(address indexed who, uint256 amount, uint256 tokens);
    event Redeem(address indexed who, uint256 amount, uint256 tokens);

    constructor(IToken _underlying, IComptroller _comptroller, uint8 _decimals) {
        underlying = _underlying;
        comptroller = _comptroller;
        decimals = _decimals;
        admin = msg.sender;
    }

    function getCash() public view returns (uint256) {
        return underlying.balanceOf(address(this));
    }

    function exchangeRateStored() public view returns (uint256) {
        if (totalSupply == 0) return RATE_SCALE;
        return ((totalCash + totalBorrows - totalReserves) * RATE_SCALE) / totalSupply;
    }

    function balanceOfUnderlying(address who) external view returns (uint256) {
        return (balanceOf[who] * exchangeRateStored()) / RATE_SCALE;
    }

    function mint(uint256 amount) external returns (uint256) {
        uint256 rate = exchangeRateStored();
        underlying.transferFrom(msg.sender, address(this), amount);
        totalCash += amount;
        uint256 tokens = (amount * RATE_SCALE + rate - 1) / rate;
        balanceOf[msg.sender] += tokens;
        totalSupply += tokens;
        emit Mint(msg.sender, amount, tokens);
        return tokens;
    }

    /// @notice Redeem an amount of underlying, debiting the hToken balance that
    ///         corresponds to it at the stored exchange rate. The comptroller
    ///         has the last word: the collateral that backs an open borrow
    ///         cannot be redeemed out from under it.
    function redeemUnderlying(uint256 amount) external returns (uint256) {
        uint256 rate = exchangeRateStored();
        uint256 tokens = (amount * RATE_SCALE + rate - 1) / rate;
        require(balanceOf[msg.sender] >= tokens, "insufficient balance");
        require(getCash() >= amount, "insufficient cash");
        balanceOf[msg.sender] -= tokens;
        totalSupply -= tokens;
        totalCash -= amount;
        require(comptroller.borrowAllowed(address(this), msg.sender, 0), "insufficient collateral");
        underlying.transfer(msg.sender, amount);
        emit Redeem(msg.sender, amount, tokens);
        return tokens;
    }

    function borrow(uint256 amount) external returns (uint256) {
        require(comptroller.borrowAllowed(address(this), msg.sender, amount), "borrow not allowed");
        require(getCash() >= amount, "insufficient cash");
        borrowBalance[msg.sender] += amount;
        totalBorrows += amount;
        totalCash -= amount;
        underlying.transfer(msg.sender, amount);
        return amount;
    }

    function repayBorrow(uint256 amount) external {
        if (amount > borrowBalance[msg.sender]) amount = borrowBalance[msg.sender];
        underlying.transferFrom(msg.sender, address(this), amount);
        borrowBalance[msg.sender] -= amount;
        totalBorrows -= amount;
        totalCash += amount;
    }

    function repayBorrowBehalf(address who, uint256 amount) external {
        if (amount > borrowBalance[who]) amount = borrowBalance[who];
        underlying.transferFrom(msg.sender, address(this), amount);
        borrowBalance[who] -= amount;
        totalBorrows -= amount;
        totalCash += amount;
    }
}
