// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public gov;
    IERC20 public treasury;
    uint256 public quorum;
    uint256 public constant TIMELOCK = 2 days;
    uint256 public count;
    struct Prop { address target; bytes data; uint256 forVotes; bool executed; uint256 createdAt; }
    mapping(uint256 => Prop) public props;

    constructor(address _gov, address _treasury, uint256 _quorum) {
        gov = IERC20(_gov);
        treasury = IERC20(_treasury);
        quorum = _quorum;
    }

    function propose(address target, bytes calldata data) external returns (uint256 id) {
        id = count++;
        props[id] = Prop(target, data, 0, false, block.timestamp);
    }

    function vote(uint256 id, bool support) external {
        if (support) props[id].forVotes += gov.balanceOf(msg.sender);
    }

    function execute(uint256 id) external {
        Prop storage p = props[id];
        require(!p.executed, "done");
        require(p.forVotes >= quorum, "quorum");
        require(block.timestamp >= p.createdAt + TIMELOCK, "timelock");
        p.executed = true;
        (bool ok, ) = p.target.call(p.data);
        require(ok, "call failed");
    }
}
