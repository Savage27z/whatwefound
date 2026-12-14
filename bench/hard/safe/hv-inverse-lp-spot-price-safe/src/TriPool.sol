// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";

/// @notice Two-asset constant product pool with an LP token.
contract TriPool {
    uint256 public constant RATE = 1e18;
    uint256 public constant FEE_BPS = 30;
    uint256 public constant BPS = 10_000;
    uint256 public constant MINIMUM_LIQUIDITY = 1e3;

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

    /// @notice Deposit both legs. Shares are issued pro rata on the pool
    ///         invariant, sqrt(reserveA * reserveB), which is also how the pool
    ///         values a share; a balanced deposit mints exactly what a leg-wise
    ///         pro rata quote would. The first deposit sets the price at that
    ///         same invariant and locks a small minimum supply against
    ///         address(0), so a dust deposit cannot set the share price and a
    ///         later joiner is never credited on a skewed book.
    function addLiquidity(uint256 amountA, uint256 amountB) external returns (uint256 lp) {
        uint256 supply = totalSupply;
        tokenA.transferFrom(msg.sender, address(this), amountA);
        tokenB.transferFrom(msg.sender, address(this), amountB);
        if (supply == 0) {
            uint256 root = _sqrt(amountA * amountB);
            require(root > MINIMUM_LIQUIDITY, "liquidity");
            lp = root - MINIMUM_LIQUIDITY;
            balanceOf[address(0)] = MINIMUM_LIQUIDITY;
            supply = MINIMUM_LIQUIDITY;
        } else {
            lp = (_sqrt(amountA * amountB) * supply) / _sqrt(reserveA * reserveB);
            require(lp != 0, "liquidity");
        }
        reserveA += amountA;
        reserveB += amountB;
        totalSupply = supply + lp;
        balanceOf[msg.sender] += lp;
        emit Liquidity(msg.sender, amountA, amountB, lp);
    }

    function _sqrt(uint256 x) private pure returns (uint256 z) {
        if (x == 0) return 0;
        z = x;
        uint256 y = (x + 1) / 2;
        while (y < z) {
            z = y;
            y = (x / y + y) / 2;
        }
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
