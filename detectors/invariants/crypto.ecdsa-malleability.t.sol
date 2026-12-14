// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Claim contract that dedupes on raw signature bytes -> malleated twin is accepted.
contract ClaimStub {
    uint256 internal constant HALF_N = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
    uint256 internal constant N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;

    mapping(bytes32 => bool) public usedSig;
    mapping(address => uint256) public claimed;
    address public signer;

    constructor(address s) { signer = s; }

    function claim(uint256 amount, uint8 v, bytes32 r, bytes32 s) external {
        bytes32 h = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", keccak256(abi.encode(msg.sender, amount))));
        address rec = ecrecover(h, v, r, s);
        require(rec == signer, "bad signer");
        bytes32 key = keccak256(abi.encodePacked(r, s, v)); // BUG SHAPE: keyed on signature bytes
        require(!usedSig[key], "used");
        usedSig[key] = true;
        claimed[msg.sender] += amount;
    }

    function _halfN() external pure returns (uint256) { return HALF_N; }
    function _n() external pure returns (uint256) { return N; }
}

contract MalleabilityHandler is Test {
    ClaimStub public claim;
    uint8 internal v;
    bytes32 internal r;
    bytes32 internal s;
    address public attacker;

    constructor(ClaimStub c, uint8 _v, bytes32 _r, bytes32 _s, address a) {
        claim = c; v = _v; r = _r; s = _s; attacker = a;
    }

    function claimBoth() public {
        vm.prank(attacker);
        try claim.claim(1 ether, v, r, s) {} catch {}
        uint256 n = claim._n();
        uint8 v2 = uint8(55 - uint256(v));
        bytes32 s2 = bytes32(n - uint256(s));
        vm.prank(attacker);
        try claim.claim(1 ether, v2, r, s2) {} catch {}
    }
}

contract MalleabilityInvariantTest is Test {
    ClaimStub claim;
    MalleabilityHandler handler;
    uint256 internal pk = 0xA11CE;

    function setUp() public {
        claim = new ClaimStub(vm.addr(pk));
        address attacker = address(0xBEEF);
        bytes32 digest = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", keccak256(abi.encode(attacker, uint256(1 ether)))));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        assertLe(uint256(s), claim._halfN(), "vm.sign must emit canonical low-s");
        handler = new MalleabilityHandler(claim, v, r, s, attacker);
        targetContract(address(handler));
    }

    /// One authorisation may pay out once, regardless of the signature encoding.
    function invariant_one_sig_one_claim() public view {
        assertLe(claim.claimed(address(0xBEEF)), 1 ether, "malleated signature replayed");
    }
}
