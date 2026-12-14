// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MockERC20} from "./MockERC20.sol";
import {HookableERC20} from "./HookableERC20.sol";
import {Math} from "./Math.sol";

/// @notice Uniswap-V2-style constant product pool: 0.30% fee, LP shares, and
///         reserves that are updated from *measured balance deltas* rather than
///         from the requested amounts (so hook/fee-on-transfer tokens cannot
///         desync accounting).
///
/// Invariants this is built for:
///   reserve_i == token_i.balanceOf(pool)      (accounting == custody)
///   (r0 * r1) / L^2 never decreases            (k per LP share, i.e. fees only ever accrue)
///   sum over LPs of floor(lp_i * r / L) <= r   (no LP can claim more than the pool holds)
contract ConstantProductPool {
    using Math for uint256;

    uint256 public constant BPS = 10_000;
    /// @notice Shares permanently locked on the first deposit (V2-style), which
    ///         keeps `totalSupply` away from zero and blunts first-depositor maths.
    uint256 public constant MINIMUM_LIQUIDITY = 1e3;

    MockERC20 public immutable token0;
    HookableERC20 public immutable token1;

    uint256 public feeBps;

    uint256 public reserve0;
    uint256 public reserve1;

    uint256 public totalSupply;
    mapping(address => uint256) public lpBalance;

    event Mint(address indexed provider, uint256 amount0, uint256 amount1, uint256 shares);
    event Burn(address indexed provider, uint256 amount0, uint256 amount1, uint256 shares);
    event Swap(address indexed sender, bool zeroForOne, uint256 amountIn, uint256 amountOut);
    event Sync(uint256 reserve0, uint256 reserve1);

    error InsufficientLiquidity();
    error InsufficientOutput();
    error InsufficientShares();
    error ZeroAmount();

    constructor(MockERC20 _token0, HookableERC20 _token1) {
        token0 = _token0;
        token1 = _token1;
        feeBps = 30;
    }

    // ------------------------------------------------------------------ views

    function k() public view returns (uint256) {
        return reserve0 * reserve1;
    }

    /// @notice k normalised by LP supply squared, scaled by 1e18. Fees push it up;
    ///         adding/removing liquidity leaves it flat (up to floor rounding).
    function normalizedK() public view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return 0;
        return (reserve0 * reserve1).mulDiv(1e18, supply * supply);
    }

    /// @notice Constant-product output for `amountIn`, with the pool fee applied to the input.
    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut) public view returns (uint256) {
        if (amountIn == 0 || reserveIn == 0 || reserveOut == 0) return 0;
        uint256 amountInWithFee = amountIn * (BPS - feeBps);
        uint256 numerator = amountInWithFee * reserveOut;
        uint256 denominator = reserveIn * BPS + amountInWithFee;
        return numerator / denominator;
    }

    // -------------------------------------------------------------- mutations

    function addLiquidity(uint256 amount0, uint256 amount1) external returns (uint256 shares) {
        if (amount0 == 0 || amount1 == 0) revert ZeroAmount();
        uint256 received0 = _pull(token0, msg.sender, amount0);
        uint256 received1 = _pull(MockERC20(address(token1)), msg.sender, amount1);

        uint256 supply = totalSupply;
        if (supply == 0) {
            shares = _sqrt(received0 * received1);
            if (shares <= MINIMUM_LIQUIDITY) revert InsufficientLiquidity();
            shares -= MINIMUM_LIQUIDITY;
            totalSupply = MINIMUM_LIQUIDITY; // locked forever
        } else {
            uint256 s0 = received0 * supply / reserve0;
            uint256 s1 = received1 * supply / reserve1;
            shares = s0 < s1 ? s0 : s1;
            if (shares == 0) revert InsufficientShares();
        }

        reserve0 = token0.balanceOf(address(this));
        reserve1 = token1.balanceOf(address(this));
        totalSupply += shares;
        lpBalance[msg.sender] += shares;
        emit Mint(msg.sender, amount0, amount1, shares);
    }

    function removeLiquidity(uint256 shares) external returns (uint256 amount0, uint256 amount1) {
        uint256 supply = totalSupply;
        if (shares == 0 || shares > lpBalance[msg.sender]) revert InsufficientShares();
        amount0 = shares * reserve0 / supply;
        amount1 = shares * reserve1 / supply;
        if (amount0 == 0 && amount1 == 0) revert InsufficientOutput();

        lpBalance[msg.sender] -= shares;
        totalSupply -= shares;
        reserve0 = token0.balanceOf(address(this)) - amount0;
        reserve1 = token1.balanceOf(address(this)) - amount1;
        token0.transfer(msg.sender, amount0);
        token1.transfer(msg.sender, amount1);
        emit Burn(msg.sender, amount0, amount1, shares);
    }

    /// @notice Swaps `amountIn` of token0 (zeroForOne) or token1 for the other token.
    function swap(bool zeroForOne, uint256 amountIn, uint256 minOut) external returns (uint256 amountOut) {
        if (amountIn == 0) revert ZeroAmount();
        (MockERC20 tokenIn, MockERC20 tokenOut) =
            zeroForOne ? (token0, MockERC20(address(token1))) : (MockERC20(address(token1)), token0);
        uint256 reserveIn = zeroForOne ? reserve0 : reserve1;
        uint256 reserveOut = zeroForOne ? reserve1 : reserve0;

        uint256 received = _pull(tokenIn, msg.sender, amountIn);
        amountOut = getAmountOut(received, reserveIn, reserveOut);
        if (amountOut == 0 || amountOut > reserveOut) revert InsufficientLiquidity();
        if (amountOut < minOut) revert InsufficientOutput();

        if (zeroForOne) {
            reserve0 = token0.balanceOf(address(this));
            reserve1 = token1.balanceOf(address(this)) - amountOut;
        } else {
            reserve1 = token1.balanceOf(address(this));
            reserve0 = token0.balanceOf(address(this)) - amountOut;
        }
        tokenOut.transfer(msg.sender, amountOut);
        emit Swap(msg.sender, zeroForOne, amountIn, amountOut);
    }

    /// @notice Absorbs unsolicited transfers into the reserves (Uniswap V2 semantics).
    function sync() external {
        reserve0 = token0.balanceOf(address(this));
        reserve1 = token1.balanceOf(address(this));
        emit Sync(reserve0, reserve1);
    }

    // -------------------------------------------------------------- internals

    function _pull(MockERC20 token, address from, uint256 amount) internal returns (uint256 received) {
        uint256 before = token.balanceOf(address(this));
        token.transferFrom(from, address(this), amount);
        received = token.balanceOf(address(this)) - before;
    }

    function _sqrt(uint256 y) internal pure returns (uint256 z) {
        if (y > 3) {
            z = y;
            uint256 x = y / 2 + 1;
            while (x < z) {
                z = x;
                x = (y / x + x) / 2;
            }
        } else if (y != 0) {
            z = 1;
        }
    }
}
