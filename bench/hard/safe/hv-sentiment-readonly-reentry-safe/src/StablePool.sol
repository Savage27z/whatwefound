// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IToken} from "./Token.sol";

/// @notice Two-legged pool (ETH + token) that issues LP shares on a pro-rata
///         basis. `getRate` is the public quote integrators use to value a
///         position.
contract StablePool {
    bytes32 private constant LOCK_EXIT = keccak256("pool.exit");
    bytes32 private constant LOCK_JOIN = keccak256("pool.join");

    uint256 public constant MINIMUM_LIQUIDITY = 1e3;

    IToken public immutable token;
    address public immutable admin;

    uint256 public reserveEth;
    uint256 public reserveToken;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(bytes32 => bool) private locks;

    event Join(address indexed who, uint256 ethIn, uint256 tokenIn, uint256 lp);
    event Exit(address indexed who, uint256 ethOut, uint256 tokenOut, uint256 lp);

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

    function pools() external view returns (uint256, uint256) {
        return (reserveEth, reserveToken);
    }

    /// @notice Value of one LP share in the pool's two legs, 18 decimals.
    function getRate() public view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return 0;
        unchecked {
            return ((reserveEth + reserveToken) * 1e18) / supply;
        }
    }

    /// @notice Deposit both legs. Shares are issued in the pool's own valuation
    ///         unit - the sum of the two legs, which is what `getRate` quotes -
    ///         so a deposit can never move the price of an already-issued share.
    ///         The first deposit locks a small minimum supply against address(0).
    function join(uint256 amountToken) external payable nonReentrant(LOCK_JOIN) returns (uint256 lp) {
        token.transferFrom(msg.sender, address(this), amountToken);
        uint256 deposit = msg.value + amountToken;
        uint256 supply = totalSupply;
        uint256 value = reserveEth + reserveToken;
        reserveEth += msg.value;
        reserveToken += amountToken;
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
        emit Join(msg.sender, msg.value, amountToken, lp);
    }

    function exit(uint256 amount) external nonReentrant(LOCK_EXIT) {
        uint256 supply = totalSupply;
        uint256 ethOut = (amount * reserveEth) / supply;
        uint256 tokOut = (amount * reserveToken) / supply;
        require(balanceOf[msg.sender] >= amount, "lp");

        balanceOf[msg.sender] -= amount;
        unchecked {
            totalSupply -= amount;
            reserveEth -= ethOut;
            reserveToken -= tokOut;
        }

        (bool ok,) = msg.sender.call{value: ethOut}("");
        require(ok, "eth");

        token.transfer(msg.sender, tokOut);
        emit Exit(msg.sender, ethOut, tokOut, amount);
    }
}
