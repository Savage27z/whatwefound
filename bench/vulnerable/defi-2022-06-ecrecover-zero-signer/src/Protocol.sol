// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public token;
    address public signer; // accidentally never set => address(0)
    uint256 public reward = 1000;
    mapping(address => bool) public claimed;

    constructor(address _signer, address _token) {
        // bug: `_signer` is ignored, so signer stays address(0)
        _signer;
        token = IERC20(_token);
    }

    function claim(uint8 v, bytes32 r, bytes32 s) external {
        bytes32 h = keccak256(abi.encodePacked(msg.sender));
        require(ecrecover(h, v, r, s) == signer, "bad sig");
        require(!claimed[msg.sender], "claimed");
        claimed[msg.sender] = true;
        token.transfer(msg.sender, reward);
    }
}
