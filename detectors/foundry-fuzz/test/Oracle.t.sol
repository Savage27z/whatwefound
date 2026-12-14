// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {OracleBase, OracleRed, OracleGreen} from "../src/Oracle.sol";

contract OracleHandler is Test {
    OracleBase public feed;

    constructor(OracleBase f) {
        feed = f;
    }

    function poke(uint256 price) public {
        feed.poke(price);
    }

    function warp(uint256 secondsForward) public {
        vm.warp(block.timestamp + (secondsForward % 7200));
    }
}

contract OracleRedTest is Test {
    OracleRed feed;
    OracleHandler handler;

    function setUp() public {
        feed = new OracleRed();
        handler = new OracleHandler(feed);
        targetContract(address(handler));
    }

    /// A stale feed must never be readable.
    function invariant_no_stale_quote() public {
        if (!feed.isStale()) return;
        (bool ok, ) = address(feed).staticcall(abi.encodeWithSignature("quote()"));
        assertFalse(ok, "stale price served to consumer");
    }
}

contract OracleGreenTest is Test {
    OracleGreen feed;
    OracleHandler handler;

    function setUp() public {
        feed = new OracleGreen();
        handler = new OracleHandler(feed);
        targetContract(address(handler));
    }

    function invariant_no_stale_quote() public {
        if (!feed.isStale()) return;
        (bool ok, ) = address(feed).staticcall(abi.encodeWithSignature("quote()"));
        assertFalse(ok, "stale price served to consumer");
    }
}
