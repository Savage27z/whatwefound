// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public token;
    bytes32 public root;
    address public owner;
    mapping(address => bool) public claimed;

    constructor(address _token) {
        token = IERC20(_token);
        owner = msg.sender;
    }

    function authorize(address account, uint256 amount) external {
        require(msg.sender == owner, "not owner");
        root = keccak256(abi.encodePacked(account, amount));
    }

    function verify(bytes32 leaf, bytes32[] calldata proof) internal view returns (bool) {
        bytes32 h = leaf;
        for (uint256 i = 0; i < proof.length; i++) {
            h = keccak256(abi.encodePacked(h, proof[i]));
        }
        return h == root;
    }

    function claim(address account, uint256 amount, bytes32[] calldata proof) external {
        require(!claimed[account], "already claimed");
        bytes32 leaf = keccak256(abi.encodePacked(account, amount));
        require(verify(leaf, proof), "bad proof");
        claimed[account] = true;
        token.transfer(account, amount);
    }
}
