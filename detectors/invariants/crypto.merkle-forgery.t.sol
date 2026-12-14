// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Airdrop that hashes unordered pairs and does not bound proof length.
contract AirdropStub {
    bytes32 public root;
    mapping(address => bool) public claimed;

    constructor(bytes32 r) { root = r; }

    function processProof(bytes32 leaf, bytes32[] calldata proof) public pure returns (bytes32) {
        bytes32 h = leaf;
        for (uint256 i; i < proof.length; ++i) {
            h = keccak256(abi.encodePacked(h, proof[i])); // BUG SHAPE: no sort, no prefix
        }
        return h;
    }

    function claim(bytes32 leaf, bytes32[] calldata proof, uint256 amount) external {
        require(processProof(leaf, proof) == root, "bad proof");
        require(!claimed[msg.sender], "claimed");
        claimed[msg.sender] = true;
        amount; // payout omitted for the skeleton
    }
}

contract MerkleHandler is Test {
    AirdropStub public drop;

    constructor(AirdropStub d) { drop = d; }

    /// Forge a claim by presenting the root itself as a leaf with an empty proof.
    function forgeEmptyProof() public {
        bytes32[] memory empty = new bytes32[](0);
        try drop.claim(drop.root(), empty, 1 ether) {} catch {}
    }

    /// Forge by presenting internal-node-as-leaf (second preimage) with a swapped pair.
    function forgeInternalNode(bytes32 a, bytes32 b) public {
        bytes32[] memory proof = new bytes32[](1);
        proof[0] = b;
        bytes32 forgedLeaf = keccak256(abi.encodePacked(a, b));
        try drop.claim(forgedLeaf, proof, 1 ether) {} catch {}
    }
}

contract MerkleForgeryInvariantTest is Test {
    AirdropStub drop;
    MerkleHandler handler;

    function setUp() public {
        bytes32 leafA = keccak256(abi.encodePacked(address(0xAAA), uint256(1 ether)));
        bytes32 leafB = keccak256(abi.encodePacked(address(0xBBB), uint256(1 ether)));
        bytes32 r = keccak256(abi.encodePacked(leafA, leafB));
        drop = new AirdropStub(r);
        handler = new MerkleHandler(drop);
        targetContract(address(handler));
    }

    /// Only addresses present in the tree's leaf set may claim.
    function invariant_only_tree_members_claim() public view {
        assertTrue(!drop.claimed(address(handler)), "claimed without a membership proof");
    }
}
