// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

contract GovToken {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function transfer(address to, uint256 a) external returns (bool) {
        balanceOf[msg.sender] -= a; balanceOf[to] += a; return true;
    }
}

/// Governor whose weight is the live balance: flash-loaned stake = instant quorum.
contract GovStub {
    GovToken public token;
    uint256 public constant QUORUM = 1_000_000e18;
    mapping(address => uint256) public votes; // BUG SHAPE: live balance, no snapshot
    uint256 public yesVotes;
    bool public executed;

    constructor(GovToken t) { token = t; }

    function castVote() external {
        uint256 w = token.balanceOf(msg.sender);
        votes[msg.sender] += w;
        yesVotes += w;
    }

    function execute() external {
        require(yesVotes >= QUORUM, "quorum");
        executed = true;
    }
}

contract GovHandler is Test {
    GovToken public token;
    GovStub public gov;
    uint256 public borrowed;

    constructor(GovToken t, GovStub g) { token = t; gov = g; }

    /// flash-loan shaped: mint (stand-in for a loan), vote, execute, then return the tokens
    function flashVote(uint256 amt) public {
        amt = bound(amt, 1, 2_000_000e18);
        token.mint(address(this), amt);
        borrowed = amt;
        gov.castVote();
        gov.execute();
        token.transfer(address(0xdead), amt);
    }
}

contract FlashGovernanceInvariantTest is Test {
    GovToken token;
    GovStub gov;
    GovHandler handler;

    function setUp() public {
        token = new GovToken();
        gov = new GovStub(token);
        handler = new GovHandler(token, gov);
        targetContract(address(handler));
    }

    /// A vote must not count capital that leaves in the same transaction.
    function invariant_quorum_requires_retained_stake() public view {
        assertTrue(!gov.executed(), "proposal executed with flash-loaned voting power");
    }
}
