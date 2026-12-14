// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";

/// @notice Two-asset constant product pool with an LP token.
contract TriPool {
    uint256 public constant RATE = 1e18;
    uint256 public constant FEE_BPS = 30;
    uint256 public constant BPS = 10_000;

    IToken public immutable tokenA;
    IToken public immutable tokenB;

    uint256 public reserveA;
    uint256 public reserveB;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Liquidity(address indexed who, uint256 a, uint256 b, uint256 lp);
    event Swap(address indexed who, bool aForB, uint256 amountIn, uint256 amountOut);

    constructor(IToken _a, IToken _b) {
        tokenA = _a;
        tokenB = _b;
    }

    function reserves() external view returns (uint256, uint256) {
        return (reserveA, reserveB);
    }

    function transfer(address to, uint256 amt) external returns (bool) {
        balanceOf[msg.sender] -= amt;
        balanceOf[to] += amt;
        return true;
    }

    function approve(address spender, uint256 amt) external returns (bool) {
        allowance[msg.sender][spender] = amt;
        return true;
    }

    function transferFrom(address from, address to, uint256 amt) external returns (bool) {
        if (allowance[from][msg.sender] != type(uint256).max) {
            allowance[from][msg.sender] -= amt;
        }
        balanceOf[from] -= amt;
        balanceOf[to] += amt;
        return true;
    }

    function addLiquidity(uint256 amountA, uint256 amountB) external returns (uint256 lp) {
        uint256 supply = totalSupply;
        if (supply == 0) {
            lp = amountA;
        } else {
            uint256 fromA = (amountA * supply) / reserveA;
            uint256 fromB = (amountB * supply) / reserveB;
            lp = fromA < fromB ? fromA : fromB;
        }
        tokenA.transferFrom(msg.sender, address(this), amountA);
        tokenB.transferFrom(msg.sender, address(this), amountB);
        reserveA += amountA;
        reserveB += amountB;
        totalSupply += lp;
        balanceOf[msg.sender] += lp;
        emit Liquidity(msg.sender, amountA, amountB, lp);
    }

    function removeLiquidity(uint256 lp) external returns (uint256 outA, uint256 outB) {
        uint256 supply = totalSupply;
        outA = (lp * reserveA) / supply;
        outB = (lp * reserveB) / supply;
        balanceOf[msg.sender] -= lp;
        totalSupply -= lp;
        reserveA -= outA;
        reserveB -= outB;
        tokenA.transfer(msg.sender, outA);
        tokenB.transfer(msg.sender, outB);
        emit Liquidity(msg.sender, outA, outB, 0);
    }

    function _swap(uint256 amountIn, uint256 rIn, uint256 rOut) private returns (uint256 out) {
        uint256 net = (amountIn * (BPS - FEE_BPS)) / BPS;
        out = (rOut * net) / (rIn + net);
    }

    function swapAForB(uint256 amountIn) external returns (uint256 out) {
        tokenA.transferFrom(msg.sender, address(this), amountIn);
        reserveA += amountIn;
        out = _swap(amountIn, reserveA - amountIn, reserveB);
        reserveB -= out;
        tokenB.transfer(msg.sender, out);
        emit Swap(msg.sender, true, amountIn, out);
    }

    function swapBForA(uint256 amountIn) external returns (uint256 out) {
        tokenB.transferFrom(msg.sender, address(this), amountIn);
        reserveB += amountIn;
        out = _swap(amountIn, reserveB - amountIn, reserveA);
        reserveA -= out;
        tokenA.transfer(msg.sender, out);
        emit Swap(msg.sender, false, amountIn, out);
    }
}
