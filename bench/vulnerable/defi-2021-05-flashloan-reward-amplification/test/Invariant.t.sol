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
    MockToken asset; Protocol p; Lender lender; MockToken reward;
    constructor(MockToken _a, Protocol _p, Lender _l, MockToken _r) { asset = _a; p = _p; lender = _l; reward = _r; }
    function attack() external { lender.flashLoan(1_000_000e18); }
    function onFlashLoan(uint256 amt) external returns (bool) {
        asset.approve(address(p), amt);
        p.deposit(amt);
        p.harvest();
        p.withdraw(amt);
        asset.transfer(address(lender), amt);
        return true;
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken A = new MockToken();
        MockToken R = new MockToken();
        Protocol p = new Protocol(address(A), address(R));
        Lender lender = new Lender(A);
        A.mint(address(lender), 1_000_000e18);
        R.mint(address(p), 5_000_000e18);

        Attacker atk = new Attacker(A, p, lender, R);
        uint256 before = R.balanceOf(address(atk));
        try atk.attack() {} catch {}

        assertEq(R.balanceOf(address(atk)), before, "flash loan extracted instant reward");
    }
}
