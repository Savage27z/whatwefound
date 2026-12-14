// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    mapping(address => uint256) public balanceOf;
    mapping(bytes32 => bool) public used;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function transferWithSig(
        address from,
        address to,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        require(block.timestamp <= deadline, "expired");
        bytes32 h = keccak256(abi.encodePacked(from, to, value, deadline, block.chainid));
        require(!used[h], "replayed");
        require(ecrecover(h, v, r, s) == from, "bad sig");
        used[h] = true;
        balanceOf[from] -= value;
        balanceOf[to] += value;
    }
}
