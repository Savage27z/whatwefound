// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice ERC20 with a switchable transfer hook: a configurable cut of every
///         transfer can be burned or sent to a sink. This is the stand-in for the
///         "hookable / fee-on-transfer / rebasing-adjacent" token that breaks
///         pools which trust `amountIn` instead of measuring what arrived.
contract HookableERC20 {
    string public name;
    string public symbol;
    uint8 public immutable decimals;
    uint256 public totalSupply;

    /// @notice Basis points of every transfer skimmed by the hook.
    uint256 public hookFeeBps;
    /// @notice Where the skimmed cut goes; address(0) burns it.
    address public hookSink;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(string memory _name, string memory _symbol, uint8 _decimals) {
        name = _name;
        symbol = _symbol;
        decimals = _decimals;
    }

    function setHook(uint256 feeBps, address sink) external {
        require(feeBps <= 300, "hook too large");
        hookFeeBps = feeBps;
        hookSink = sink;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "ERC20: insufficient allowance");
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    function mint(address to, uint256 amount) external {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(balanceOf[from] >= amount, "ERC20: transfer exceeds balance");
        uint256 cut = (amount * hookFeeBps) / 10_000;
        balanceOf[from] -= amount;
        balanceOf[to] += amount - cut;
        if (cut > 0) {
            if (hookSink == address(0)) {
                totalSupply -= cut;
            } else {
                balanceOf[hookSink] += cut;
            }
            emit Transfer(from, hookSink, cut);
        }
        emit Transfer(from, to, amount - cut);
    }
}
