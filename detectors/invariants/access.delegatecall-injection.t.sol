// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

/// Privileged store: only its `owner` may rotate the keeper.
contract DataStoreStub {
    address public owner;
    address public keeper;

    constructor() {
        owner = msg.sender;
    }

    function setOwner(address o) external {
        require(msg.sender == owner, "not owner");
        owner = o;
    }

    function putKeeper(address k) external {
        require(msg.sender == owner, "not owner");
        keeper = k;
    }
}

/// Router/manager that forwards an attacker-chosen selector to an attacker-chosen target
/// while being the DataStore's owner. This is the injection primitive (Poly-Network shape).
contract ManagerStub {
    DataStoreStub public immutable store;

    constructor(DataStoreStub s) {
        store = s;
    }

    function executeTx(address to, bytes calldata data) external {
        (bool ok,) = to.call(data);
        require(ok, "call failed");
    }
}

contract InjectionHandler is Test {
    ManagerStub public manager;
    DataStoreStub public store;
    address public constant ATTACKER = address(0xBEEF);

    constructor(ManagerStub m, DataStoreStub s) {
        manager = m;
        store = s;
    }

    function rotateKeeper() public {
        vm.prank(ATTACKER);
        try manager.executeTx(address(store), abi.encodeWithSignature("putKeeper(address)", ATTACKER)) {} catch {}
    }

    function rotateKeeperViaDelegatecall() public {
        vm.prank(ATTACKER);
        try manager.executeTx(address(store), abi.encodeWithSignature("setOwner(address)", ATTACKER)) {} catch {}
    }
}

contract DelegatecallInjectionInvariantTest is Test {
    DataStoreStub store;
    ManagerStub manager;
    InjectionHandler handler;

    function setUp() public {
        store = new DataStoreStub();
        manager = new ManagerStub(store);
        store.setOwner(address(manager)); // the manager is the privileged caller, as in Poly Network
        handler = new InjectionHandler(manager, store);
        targetContract(address(handler));
    }

    /// The store's privileged state must not be writable through the router.
    function invariant_keeper_not_rotated_by_router() public view {
        assertEq(store.keeper(), address(0), "attacker rotated the keeper through the manager");
    }

    function invariant_store_owner_is_manager() public view {
        assertEq(store.owner(), address(manager), "store ownership changed");
    }
}
