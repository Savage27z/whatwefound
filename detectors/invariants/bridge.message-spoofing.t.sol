// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Replica that accepts proofs against a root set, with the zero root mistakenly acceptable.
contract ReplicaStub {
    mapping(bytes32 => uint256) public confirmAt;
    uint256 public totalMinted;
    mapping(address => uint256) public minted;

    constructor() {
        confirmAt[bytes32(0)] = 1; // BUG SHAPE: zero root initialised as confirmed
    }

    function prove(bytes32 leaf, bytes32[] calldata proof) public pure returns (bytes32) {
        bytes32 h = leaf;
        for (uint256 i; i < proof.length; ++i) {
            h = keccak256(abi.encode(h, proof[i]));
        }
        return h;
    }

    function process(bytes32 leaf, bytes32[] calldata proof, address to, uint256 amount) external {
        bytes32 root = prove(leaf, proof);
        require(confirmAt[root] != 0, "not proven");
        minted[to] += amount;
        totalMinted += amount;
    }
}

contract SpoofHandler is Test {
    ReplicaStub public replica;

    constructor(ReplicaStub r) { replica = r; }

    function forgeMessage(uint256 amount) public {
        amount = bound(amount, 1, 1_000_000e18);
        bytes32 leaf = keccak256(abi.encode(address(this), amount));
        // a "proof" that resolves to the accepted zero root, plus the real zero-root shortcut
        bytes32[] memory proof = new bytes32[](0);
        try replica.process(leaf, proof, address(this), amount) {} catch {}
        try replica.process(bytes32(0), proof, address(this), amount) {} catch {}
    }
}

contract SpoofingInvariantTest is Test {
    ReplicaStub replica;
    SpoofHandler handler;

    function setUp() public {
        replica = new ReplicaStub();
        handler = new SpoofHandler(replica);
        targetContract(address(handler));
    }

    /// Nothing can be minted against a message that the source chain never emitted.
    function invariant_nothing_minted_without_source_deposit() public view {
        assertEq(replica.totalMinted(), 0, "spoofed message minted");
    }
}
