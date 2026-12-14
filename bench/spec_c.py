# Specs group C: signature / access / arithmetic / slippage (5 cases)

COMMON_META = dict(scope="defi", confidence="high", source="SWC / DeFiHackLabs / audits")

TOKEN = """// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}
"""

CASES = []

# ----------------------------------------------------- 1 signature replay
CASES.append(dict(
    **COMMON_META,
    slug="permit-signature-replay", year=2022, month=5,
    title="Transfer-with-signature: no nonce lets a signed transfer be replayed",
    chain="ethereum", protocol_type=["wallet", "infra"],
    cls="access.signature-replay", secondary=["crypto.domain-separation"],
    impact_class=["loss-of-funds", "theft"], severity="high", loss_usd=None,
    incident_date="2022-05-01",
    root_cause="transferWithSig hashes (from,to,value,deadline) with no nonce and no used-digest tracking; the same signature can be submitted repeatedly to move the signer's balance each time.",
    vulnerable_pattern="Meta-transaction/permit signature verified over fields that omit a nonce.",
    preconditions=["Victim has signed one transfer", "Signature is observable (public mempool/logs)"],
    attack_steps=["Observe a signed transfer", "Re-broadcast the identical signature repeatedly", "Each replay moves value again"],
    fix="Include and increment a per-signer nonce (or mark the digest as used) and bind chainId.",
    detection=dict(
        code_signals=["ecrecover over (from,to,value,deadline)", "no nonce", "no used-hash mapping"],
        grep=["ecrecover", "nonce", "deadline", "permit"],
        invariants=["each signature authorises at most one transfer"],
        questions=["Does the signed digest include a nonce/chainId?"],
    ),
    references=["https://eips.ethereum.org/EIPS/eip-2612", "https://eips.ethereum.org/EIPS/eip-712"],
    tags=["signature", "replay", "permit"],
    fix_commit_or_ref="add nonce + used-digest guard",
    notes="Replayable permit class (EIP-2612 requires nonces); modelled without EIP-712 to keep the harness dependency-free.",
    vuln_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    mapping(address => uint256) public balanceOf;
    mapping(bytes32 => bool) public used;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function transferWithSig(
        address from,
        address to,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        require(block.timestamp <= deadline, "expired");
        bytes32 h = keccak256(abi.encodePacked(from, to, value, deadline));
        require(ecrecover(h, v, r, s) == from, "bad sig");
        balanceOf[from] -= value;
        balanceOf[to] += value;
    }
}
""",
    fixed_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    mapping(address => uint256) public balanceOf;
    mapping(bytes32 => bool) public used;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
    }

    function transferWithSig(
        address from,
        address to,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        require(block.timestamp <= deadline, "expired");
        bytes32 h = keccak256(abi.encodePacked(from, to, value, deadline, block.chainid));
        require(!used[h], "replayed");
        require(ecrecover(h, v, r, s) == from, "bad sig");
        used[h] = true;
        balanceOf[from] -= value;
        balanceOf[to] += value;
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: access.signature-replay

Defect: `transferWithSig` verifies a signature over (from,to,value,deadline)
with no nonce and no used-digest record. The same signature can be re-submitted
indefinitely, each time moving `value` from `from` again.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        uint256 pk = 0xA11CE;
        address owner = vm.addr(pk);
        address attacker = address(0xBAD);
        p.mint(owner, 500);
        uint256 deadline = block.timestamp + 1000;
        bytes32 h = keccak256(abi.encodePacked(owner, attacker, uint256(100), deadline));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, h);

        for (uint256 i = 0; i < 5; i++) {
            try p.transferWithSig(owner, attacker, 100, deadline, v, r, s) {} catch {}
        }

        assertLe(p.balanceOf(attacker), 100, "signature replay moved funds more than once");
    }
}
""",
))

# ------------------------------------------------ 2 ecrecover zero check
CASES.append(dict(
    **COMMON_META,
    slug="ecrecover-zero-signer", year=2022, month=6,
    title="Claim verifier accepts ecrecover()==address(0) with unset signer",
    chain="ethereum", protocol_type=["launchpad", "other"],
    cls="crypto.sig-verification-skip", secondary=["access.unprotected-init"],
    impact_class=["loss-of-funds", "mint-inflation"], severity="high", loss_usd=None,
    incident_date="2022-06-01",
    root_cause="The contract verifies ecrecover(...) == signer but never checks the recovered address is non-zero, and signer was left at address(0). An invalid signature makes ecrecover return address(0), which equals the stored signer, so any caller passes verification.",
    vulnerable_pattern="ecrecover result compared to a signer without a `!= address(0)` guard; signer uninitialised.",
    preconditions=["signer is address(0) (unset)", "claim mints/transfers value on valid signature"],
    attack_steps=["Call claim with a junk signature (v=27,r=0,s=0)", "ecrecover returns address(0) which equals signer", "Receive the reward"],
    fix="Require the recovered address to be non-zero and set the signer in the constructor.",
    detection=dict(
        code_signals=["ecrecover(...) == signer", "no address(0) check", "signer default"],
        grep=["ecrecover", "signer", "address(0)"],
        invariants=["verification rejects all-zero recovered signer"],
        questions=["Is the recovered signer checked against address(0)?"],
    ),
    references=["https://swcregistry.io/docs/SWC-117", "https://swcregistry.io/docs/SWC-118"],
    tags=["signature", "ecrecover", "zero-address"],
    fix_commit_or_ref="check recovered != address(0); init signer",
    notes="Canonical ecrecover-returns-zero signature-bypass pattern.",
    vuln_src="""// SPDX-License-Identifier: MIT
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
""",
    fixed_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}

contract Protocol {
    IERC20 public token;
    address public signer;
    uint256 public reward = 1000;
    mapping(address => bool) public claimed;

    constructor(address _signer, address _token) {
        signer = _signer;
        token = IERC20(_token);
    }

    function claim(uint8 v, bytes32 r, bytes32 s) external {
        bytes32 h = keccak256(abi.encodePacked(msg.sender));
        address rec = ecrecover(h, v, r, s);
        require(rec != address(0) && rec == signer, "bad sig");
        require(!claimed[msg.sender], "claimed");
        claimed[msg.sender] = true;
        token.transfer(msg.sender, reward);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: crypto.sig-verification-skip

Defect: `signer` is never set (stays address(0)) and `claim` does not check
the recovered address against address(0). A junk signature makes ecrecover
return 0, which equals `signer`, so the check passes for anyone.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
}

contract Claimer {
    Protocol p;
    constructor(Protocol _p) { p = _p; }
    function attack() external { p.claim(27, bytes32(0), bytes32(0)); }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(0x1234), address(T));
        T.mint(address(p), 1000);

        Claimer c = new Claimer(p);
        uint256 before = T.balanceOf(address(c));
        try c.attack() {} catch {}

        assertEq(T.balanceOf(address(c)), before, "junk signature (zero signer) authorised claim");
    }
}
""",
))

# -------------------------------------------------------- 3 tx.origin auth
CASES.append(dict(
    **COMMON_META,
    slug="tx-origin-phishing", year=2018, month=4,
    title="Wallet authorises on tx.origin, enabling phishing-contract drain",
    chain="ethereum", protocol_type=["wallet", "infra"],
    cls="access.tx-origin", secondary=["access.missing-modifier"],
    impact_class=["loss-of-funds", "theft"], severity="high", loss_usd=None,
    incident_date="2018-04-01",
    root_cause="withdraw() checks tx.origin == owner instead of msg.sender. When the owner interacts with a malicious contract, tx.origin remains the owner, so the malicious contract passes the check and receives the funds.",
    vulnerable_pattern="authorisation uses tx.origin (phishable via intermediary contract).",
    preconditions=["Owner transacts with an attacker contract", "Wallet checks tx.origin"],
    attack_steps=["Lure the owner into calling the attacker contract", "Attacker contract calls withdraw()", "tx.origin is still the owner → funds sent to the attacker contract"],
    fix="Authorise on msg.sender, never tx.origin.",
    detection=dict(
        code_signals=["tx.origin ==", "require(tx.origin"],
        grep=["tx.origin", "msg.sender"],
        invariants=["authorisation never depends on tx.origin"],
        questions=["Does any auth check use tx.origin?"],
    ),
    references=["https://swcregistry.io/docs/SWC-115", "https://github.com/crytic/not-so-smart-contracts"],
    tags=["access-control", "tx.origin", "phishing"],
    fix_commit_or_ref="switch tx.origin -> msg.sender (SWC-115)",
    notes="Classic tx.origin phishing; SWC-115 canonical example.",
    vuln_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    address public owner;

    constructor() {
        owner = msg.sender;
    }

    function withdraw() external {
        require(tx.origin == owner, "not owner");
        payable(msg.sender).transfer(address(this).balance);
    }

    receive() external payable {}
}
""",
    fixed_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    address public owner;

    constructor() {
        owner = msg.sender;
    }

    function withdraw() external {
        require(msg.sender == owner, "not owner");
        payable(msg.sender).transfer(address(this).balance);
    }

    receive() external payable {}
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: access.tx-origin

Defect: `withdraw()` authorises with `tx.origin == owner`. If the owner calls an
attacker contract, that contract invokes `withdraw()`; `msg.sender` is the
attacker but `tx.origin` is still the owner, so the transfer succeeds to the
attacker.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Thief {
    Protocol p;
    constructor(Protocol _p) { p = _p; }
    function pull() external { p.withdraw(); }
    receive() external payable {}
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol(); // owner == this test contract
        vm.deal(address(p), 1 ether);

        Thief t = new Thief(p);
        uint256 start = address(t).balance;
        // the owner (this test contract / tx.origin) is tricked into calling the thief
        vm.prank(address(this), address(this));
        try t.pull() {} catch {}

        assertEq(address(t).balance, start, "tx.origin auth let a phishing contract drain the wallet");
    }
}
""",
))

# ---------------------------------------------------- 4 integer overflow
CASES.append(dict(
    **COMMON_META,
    slug="bec-batch-overflow", year=2018, month=4,
    title="BeautyChain: batchTransfer count*value overflowed to zero",
    chain="ethereum", protocol_type=["other"],
    cls="logic.integer-overflow", secondary=["logic.accounting-error"],
    impact_class=["mint-inflation", "loss-of-funds"], severity="critical", loss_usd=900000000,
    incident_date="2018-04-22",
    root_cause="batchTransfer multiplies cnt by value in unchecked arithmetic. With value=2^255 and two receivers, cnt*value wraps to 0, the balance check passes against 0, and each receiver is credited 2^255 tokens from nothing.",
    vulnerable_pattern="unchecked multiplication of user inputs used as an amount guard.",
    preconditions=["Unchecked arithmetic (Solidity <0.8 or `unchecked`)", "Amount computed from caller-controlled inputs"],
    attack_steps=["Call batchTransfer with two receivers and value=2^255", "cnt*value wraps to 0", "Balance check passes; receivers credited absurd amounts"],
    fix="Use checked arithmetic (Solidity >=0.8 or SafeMath) and validate inputs.",
    detection=dict(
        code_signals=["unchecked {", "cnt * value", "amount = array.length * value"],
        grep=["unchecked", "* value", "batchTransfer"],
        invariants=["amount == sum credited; no overflow"],
        questions=["Is a caller-controlled multiplication overflow-checked?"],
    ),
    references=["https://swcregistry.io/docs/SWC-101",
                "https://github.com/SunWeb3Sec/DeFiHackLabs/blob/main/src/test/2018-04/BEC_exp.sol"],
    tags=["arithmetic", "overflow", "bec"],
    fix_commit_or_ref="SWC-101 checked arithmetic",
    notes="BEC (BeautyChain) 2018 batchTransfer overflow, reproduced with an explicit unchecked block.",
    vuln_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    mapping(address => uint256) public balanceOf;
    uint256 public totalSupply;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
        totalSupply += amt;
    }

    function batchTransfer(address[] calldata receivers, uint256 value) external returns (bool) {
        uint256 cnt = receivers.length;
        uint256 amount;
        unchecked {
            amount = cnt * value; // overflow here
        }
        require(balanceOf[msg.sender] >= amount, "insufficient");
        balanceOf[msg.sender] -= amount;
        for (uint256 i = 0; i < cnt; i++) {
            balanceOf[receivers[i]] += value;
        }
        return true;
    }
}
""",
    fixed_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    mapping(address => uint256) public balanceOf;
    uint256 public totalSupply;

    function mint(address to, uint256 amt) external {
        balanceOf[to] += amt;
        totalSupply += amt;
    }

    function batchTransfer(address[] calldata receivers, uint256 value) external returns (bool) {
        uint256 cnt = receivers.length;
        uint256 amount = cnt * value; // checked: reverts on overflow
        require(balanceOf[msg.sender] >= amount, "insufficient");
        balanceOf[msg.sender] -= amount;
        for (uint256 i = 0; i < cnt; i++) {
            balanceOf[receivers[i]] += value;
        }
        return true;
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: logic.integer-overflow

Defect: inside an `unchecked` block, `amount = cnt * value`. With cnt=2 and
value=2^255 the product wraps to 0, so the balance guard passes and each
receiver is credited 2^255 tokens that were never debited.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        address a = address(0xA1);
        address b = address(0xB1);
        p.mint(address(this), 1000);

        address[] memory recv = new address[](2);
        recv[0] = a;
        recv[1] = b;

        uint256 supplyBefore = p.totalSupply();
        try p.batchTransfer(recv, 2 ** 255) {} catch {}

        // a receiver must not hold more than the entire pre-existing supply
        assertLe(p.balanceOf(a), supplyBefore, "overflow minted unbacked tokens");
    }
}
""",
))

# ---------------------------------------------------- 5 missing slippage
CASES.append(dict(
    **COMMON_META,
    slug="router-missing-slippage", year=2021, month=10,
    title="Router swap ignores minOut, enabling sandwich extraction",
    chain="ethereum", protocol_type=["dex", "amm"],
    cls="logic.missing-slippage", secondary=["mev.sandwich"],
    impact_class=["loss-of-funds", "mev-leak"], severity="high", loss_usd=None,
    incident_date="2021-10-01",
    root_cause="swapAToB accepts a minOut parameter but never enforces it, so a trade executes at an arbitrarily worse price after an attacker moves the pool. The victim's minOut protection is silently ignored.",
    vulnerable_pattern="swap function computes output but omits `require(out >= minOut)`.",
    preconditions=["AMM price can be moved within the same block", "Victim's minOut is not enforced"],
    attack_steps=["Attacker front-runs by selling the victim's input asset, moving the price", "Victim's swap executes at the degraded price", "Attacker buys back and captures the difference"],
    fix="Enforce `require(out >= minOut)` (and use a deadline).",
    detection=dict(
        code_signals=["function swap(...minOut...) without require(out>=minOut)", "missing deadline"],
        grep=["minOut", "minAmountOut", "amountOutMin", "require(out"],
        invariants=["executed output >= user minOut"],
        questions=["Is minOut actually compared to the output?"],
    ),
    references=["https://swcregistry.io/docs/SWC-101", "https://github.com/crytic/not-so-smart-contracts"],
    tags=["slippage", "mev", "amm"],
    fix_commit_or_ref="enforce minOut guard",
    notes="Missing minOut enforcement; the classic sandwich pre-condition.",
    vuln_src=TOKEN + """
contract Protocol {
    IERC20 public a;
    IERC20 public b;
    uint256 public rA;
    uint256 public rB;

    constructor(address _a, address _b, uint256 _rA, uint256 _rB) {
        a = IERC20(_a);
        b = IERC20(_b);
        rA = _rA;
        rB = _rB;
    }

    function swapAToB(uint256 aIn, uint256 minOut) external returns (uint256 out) {
        a.transferFrom(msg.sender, address(this), aIn);
        out = (rB * aIn) / (rA + aIn);
        rA += aIn;
        rB -= out;
        b.transfer(msg.sender, out);
        // BUG: minOut never enforced
    }

    function swapBToA(uint256 bIn) external returns (uint256 out) {
        b.transferFrom(msg.sender, address(this), bIn);
        out = (rA * bIn) / (rB + bIn);
        rB += bIn;
        rA -= out;
        a.transfer(msg.sender, out);
    }
}
""",
    fixed_src=TOKEN + """
contract Protocol {
    IERC20 public a;
    IERC20 public b;
    uint256 public rA;
    uint256 public rB;

    constructor(address _a, address _b, uint256 _rA, uint256 _rB) {
        a = IERC20(_a);
        b = IERC20(_b);
        rA = _rA;
        rB = _rB;
    }

    function swapAToB(uint256 aIn, uint256 minOut) external returns (uint256 out) {
        a.transferFrom(msg.sender, address(this), aIn);
        out = (rB * aIn) / (rA + aIn);
        require(out >= minOut, "slippage");
        rA += aIn;
        rB -= out;
        b.transfer(msg.sender, out);
    }

    function swapBToA(uint256 bIn) external returns (uint256 out) {
        b.transferFrom(msg.sender, address(this), bIn);
        out = (rA * bIn) / (rB + bIn);
        rB += bIn;
        rA -= out;
        a.transfer(msg.sender, out);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: logic.missing-slippage

Defect: `swapAToB` takes `minOut` but never compares `out` to it. After an
attacker moves the pool by selling A, the victim's swap executes at a worse
price and still succeeds, silently violating the user's slippage limit.
""",
    test_src="""// SPDX-License-Identifier: MIT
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

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken A = new MockToken();
        MockToken B = new MockToken();
        Protocol p = new Protocol(address(A), address(B), 1000, 1000);
        A.mint(address(p), 1000);
        B.mint(address(p), 1000);

        address attacker = address(0xA77);
        address victim = address(0x71C);
        A.mint(attacker, 300);
        A.mint(victim, 100);

        // attacker front-runs: dumps A, moving the pool
        vm.startPrank(attacker);
        A.approve(address(p), 300);
        p.swapAToB(300, 0);
        vm.stopPrank();

        // victim swaps with a slippage floor of 90, unaware of the moved pool
        vm.startPrank(victim);
        A.approve(address(p), 100);
        uint256 before = B.balanceOf(victim);
        bool ok = true;
        try p.swapAToB(100, 90) {} catch { ok = false; }
        vm.stopPrank();

        uint256 got = B.balanceOf(victim) - before;
        if (ok) assertGe(got, 90, "minOut was not enforced (sandwich)");
    }
}
""",
))
