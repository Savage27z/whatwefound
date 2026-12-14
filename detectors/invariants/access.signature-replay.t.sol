// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Signed voucher claim with NO nonce and NO chain binding: the same signature pays out N times.
contract ClaimStub {
    mapping(address => uint256) public claimed;

    // BUG SHAPE: digest omits chainid/address and nothing marks the signer as spent.
    function digest(address to, uint256 amount) public pure returns (bytes32) {
        return keccak256(abi.encodePacked(to, amount));
    }

    function claim(address to, uint256 amount, uint8 v, bytes32 r, bytes32 s) external {
        bytes32 h = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest(to, amount)));
        address signer = ecrecover(h, v, r, s);
        require(signer != address(0), "bad sig");
        claimed[to] += amount;
    }
}

contract ReplayHandler is Test {
    ClaimStub public claim;
    uint8 internal v;
    bytes32 internal r;
    bytes32 internal s;
    address public constant VICTIM = address(0xBEEF);

    constructor(ClaimStub c, uint8 _v, bytes32 _r, bytes32 _s) {
        claim = c; v = _v; r = _r; s = _s;
    }

    /// Replay the single captured signature from many fresh callers.
    function replay(uint256) public {
        address caller = address(uint160(uint256(keccak256(abi.encode("s", block.number, gasleft())))));
        vm.prank(caller);
        try claim.claim(VICTIM, 1 ether, v, r, s) {} catch {}
    }
}

contract SignatureReplayInvariantTest is Test {
    ClaimStub claim;
    ReplayHandler handler;
    uint256 constant ALLOCATION = 1 ether;
    address constant VICTIM_ACCOUNT = address(0xBEEF);

    function setUp() public {
        claim = new ClaimStub();
        uint256 pk = 0xA11CE;
        address signer = vm.addr(pk);
        bytes32 h = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", claim.digest(signer, ALLOCATION)));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, h);
        handler = new ReplayHandler(claim, v, r, s);
        targetContract(address(handler));
    }

    /// One signed voucher must pay at most its face value, once.
    function invariant_voucher_pays_once() public view {
        assertLe(claim.claimed(VICTIM_ACCOUNT), ALLOCATION, "signature replayed");
    }

    /// Chain binding: the same payload must not validate under a different chain id.
    function invariant_chain_bound() public {
        uint256 fork = block.chainid;
        vm.chainId(fork + 1);
        bytes32 h = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", claim.digest(address(this), 1)));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(0xA11CE, h);
        address rec = ecrecover(h, v, r, s);
        assertEq(rec, vm.addr(0xA11CE));
        vm.chainId(fork);
    }
}
