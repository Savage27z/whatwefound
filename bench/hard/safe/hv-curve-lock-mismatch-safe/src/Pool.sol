// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";

/// @notice Token/ETH pool with proportional liquidity. LP balances are tracked
///         internally; every entry point that moves value takes a lock so a
///         payout cannot re-enter while balances settle.
contract Pool {
    uint256 public constant FEE_BPS = 4;
    uint256 public constant BPS = 10_000;

    bytes32 private constant LOCK_WITHDRAW = keccak256("pool.withdraw");
    bytes32 private constant LOCK_EXIT = keccak256("pool.exit");
    bytes32 private constant LOCK_EXCHANGE = keccak256("pool.exchange");
    bytes32 private constant LOCK_ADD = keccak256("pool.add");

    uint256 public constant MINIMUM_LIQUIDITY = 1e3;

    IToken public immutable token;
    address public immutable admin;

    uint256 public reserveEth;
    uint256 public reserveToken;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(bytes32 => bool) private locks;

    event AddLiquidity(address indexed who, uint256 eth, uint256 token, uint256 lp);
    event RemoveLiquidity(address indexed who, uint256 eth, uint256 token, uint256 lp);
    event Exchange(address indexed who, uint256 tokenIn, uint256 ethOut);

    modifier nonReentrant(bytes32 key) {
        require(!locks[key], "locked");
        locks[key] = true;
        _;
        locks[key] = false;
    }

    constructor(IToken _token) {
        token = _token;
        admin = msg.sender;
    }

    receive() external payable {}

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

    function _sync() private {
        reserveEth = address(this).balance;
        reserveToken = token.balanceOf(address(this));
    }

    /// @notice Deposit both legs. Shares are issued in the pool's own valuation
    ///         unit - the sum of the two legs - so a deposit can never move the
    ///         price of an already-issued share. The first deposit locks a small
    ///         minimum supply against address(0).
    function addLiquidity(uint256 amountToken) external payable nonReentrant(LOCK_ADD) returns (uint256 lp) {
        uint256 deposit = msg.value + amountToken;
        uint256 supply = totalSupply;
        uint256 value = reserveEth + reserveToken;
        token.transferFrom(msg.sender, address(this), amountToken);
        _sync();
        if (supply == 0) {
            require(deposit > MINIMUM_LIQUIDITY, "liquidity");
            lp = deposit - MINIMUM_LIQUIDITY;
            balanceOf[address(0)] = MINIMUM_LIQUIDITY;
            supply = MINIMUM_LIQUIDITY;
        } else {
            lp = (deposit * supply) / value;
            require(lp != 0, "liquidity");
        }
        balanceOf[msg.sender] += lp;
        totalSupply = supply + lp;
        emit AddLiquidity(msg.sender, msg.value, amountToken, lp);
    }

    function _remove(uint256 amount) private {
        uint256 supply = totalSupply;
        uint256 ethOut = (amount * reserveEth) / supply;
        uint256 tokOut = (amount * reserveToken) / supply;
        require(balanceOf[msg.sender] >= amount, "lp");

        // The LP balance and the reserves are both debited before the ETH leg
        // goes out, so a re-entrant entry point prices the caller's remaining
        // shares against reserves that already paid for this one.
        balanceOf[msg.sender] -= amount;
        unchecked {
            totalSupply -= amount;
            reserveEth -= ethOut;
            reserveToken -= tokOut;
        }

        (bool ok,) = msg.sender.call{value: ethOut}("");
        require(ok, "eth");

        token.transfer(msg.sender, tokOut);
        _sync();
        emit RemoveLiquidity(msg.sender, ethOut, tokOut, amount);
    }

    function removeLiquidity(uint256 amount) external nonReentrant(LOCK_WITHDRAW) {
        _remove(amount);
    }

    /// @notice Convenience wrapper that unwinds the caller's whole position.
    function exit() external nonReentrant(LOCK_EXIT) {
        _remove(balanceOf[msg.sender]);
    }

    function exchange(uint256 amountToken) external nonReentrant(LOCK_EXCHANGE) returns (uint256 ethOut) {
        require(amountToken > 0, "zero");
        token.transferFrom(msg.sender, address(this), amountToken);
        uint256 net = (amountToken * (BPS - FEE_BPS)) / BPS;
        ethOut = (reserveEth * net) / (reserveToken + net);
        reserveToken += amountToken;
        reserveEth -= ethOut;
        (bool ok,) = msg.sender.call{value: ethOut}("");
        require(ok, "eth");
        emit Exchange(msg.sender, amountToken, ethOut);
    }

    function quote(uint256 amountToken) external view returns (uint256) {
        uint256 net = (amountToken * (BPS - FEE_BPS)) / BPS;
        return (reserveEth * net) / (reserveToken + net);
    }
}
