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

    constructor(address _token) {
        token = IERC20(_token);
    }

    function authorize(address account, uint256 amount) external {
        // vuln: amount is ignored in the committed leaf
        amount;
        root = keccak256(abi.encodePacked(account));
    }

    function verify(bytes32 leaf, bytes32[] calldata proof) internal view returns (bool) {
        bytes32 h = leaf;
        for (uint256 i = 0; i < proof.length; i++) {
            h = keccak256(abi.encodePacked(h, proof[i]));
        }
        return h == root;
    }

    function claim(address account, uint256 amount, bytes32[] calldata proof) external {
        bytes32 leaf = keccak256(abi.encodePacked(account));
        require(verify(leaf, proof), "bad proof");
        token.transfer(msg.sender, amount);
    }
}
