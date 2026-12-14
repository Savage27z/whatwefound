// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) { allowance[f][msg.sender] -= amt; balanceOf[f] -= amt; balanceOf[to] += amt; return true; }
}

interface IFlash {
    function onFlashLoan(uint256 amt) external returns (bool);
}

contract Lender {
    MockToken asset;
    constructor(MockToken _a) { asset = _a; }
    function flashLoan(uint256 amt) external {
        uint256 before = asset.balanceOf(address(this));
        asset.transfer(msg.sender, amt);
        require(IFlash(msg.sender).onFlashLoan(amt), "callback");
        require(asset.balanceOf(address(this)) >= before, "not repaid");
    }
}

contract Attacker is IFlash {
    MockToken gov; Protocol p; Lender lender; MockToken treasury;
    constructor(MockToken _g, Protocol _p, Lender _l, MockToken _t) { gov = _g; p = _p; lender = _l; treasury = _t; }
    function attack() external { lender.flashLoan(1_000_000e18); }
    function onFlashLoan(uint256 amt) external returns (bool) {
        uint256 id = p.propose(address(treasury), abi.encodeWithSignature("transfer(address,uint256)", address(this), treasury.balanceOf(address(p))));
        p.vote(id, true);
        p.execute(id);
        gov.transfer(address(lender), amt);
        return true;
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken G = new MockToken();
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(G), address(T), 500_000e18);
        Lender lender = new Lender(G);
        G.mint(address(lender), 1_000_000e18);
        T.mint(address(p), 1_000_000e18);

        Attacker atk = new Attacker(G, p, lender, T);
        uint256 before = T.balanceOf(address(atk));
        try atk.attack() {} catch {}

        assertEq(T.balanceOf(address(atk)), before, "flash-loaned voting power drained the treasury");
    }
}
