# Specs group D: accounting + flashloan + dos (5 cases)

COMMON_META = dict(scope="defi", confidence="high", source="DeFiHackLabs / rekt.news / SWC")

CASES = []

TOKEN = """// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amt) external returns (bool);
    function transferFrom(address from, address to, uint256 amt) external returns (bool);
    function approve(address spender, uint256 amt) external returns (bool);
    function balanceOf(address who) external view returns (uint256);
}
"""

MOCK = """contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) { allowance[f][msg.sender] -= amt; balanceOf[f] -= amt; balanceOf[to] += amt; return true; }
}
"""

# ------------------------------------------------ 1 reward debt mismatch
CASES.append(dict(
    **COMMON_META,
    slug="synthetix-reward-debt", year=2020, month=12,
    title="Staking rewards: rewardDebt not updated on stake allows over-claim",
    chain="ethereum", protocol_type=["staking", "yield"],
    cls="logic.reward-debt-mismatch", secondary=["logic.accounting-error"],
    impact_class=["loss-of-funds", "insolvency"], severity="high", loss_usd=None,
    incident_date="2020-12-01",
    root_cause="The accumulator-style reward contract credits per-share rewards from `balance * accRewardPerShare - rewardDebt`, but `stake()` increases `balance` without recomputing `rewardDebt`. Adding stake after rewards accrue makes the pending formula pay rewards on the larger balance for a period it did not participate in.",
    vulnerable_pattern="share/accRewardPerShare accounting where rewardDebt is not settled on every balance change.",
    preconditions=["Reward accumulator in use", "Attacker can increase stake after rewards accrue"],
    attack_steps=["Stake a small amount", "Let rewards accrue (accRewardPerShare increases)", "Add more stake without settling reward debt", "Claim — pending is computed on the inflated balance"],
    fix="Settle pending and reset rewardDebt = balance*accRewardPerShare on every stake/unstake (Synthetix StakingRewards pattern).",
    detection=dict(
        code_signals=["accRewardPerShare", "rewardDebt", "balance * acc - rewardDebt", "stake without settle"],
        grep=["accRewardPerShare", "rewardDebt", "pending", "stake("],
        invariants=["sum(pending) <= rewards distributed"],
        questions=["Is rewardDebt updated whenever balance changes?"],
    ),
    references=["https://swcregistry.io/docs/SWC-101", "https://github.com/SunWeb3Sec/DeFiHackLabs"],
    tags=["rewards", "accounting", "staking"],
    fix_commit_or_ref="Synthetix rewardDebt settlement pattern",
    notes="Synthetix-style accumulator accounting bug (a recurring audit finding).",
    vuln_src=TOKEN + """
contract Protocol {
    IERC20 public staking;
    IERC20 public reward;
    uint256 public accRewardPerShare;
    uint256 public totalStaked;
    mapping(address => uint256) public balance;
    mapping(address => uint256) public rewardDebt;

    constructor(address _s, address _r) {
        staking = IERC20(_s);
        reward = IERC20(_r);
    }

    function stake(uint256 amt) external {
        staking.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
        totalStaked += amt;
        // BUG: rewardDebt[msg.sender] not settled/updated
    }

    function notifyReward(uint256 amt) external {
        if (totalStaked > 0) accRewardPerShare += (amt * 1e18) / totalStaked;
    }

    function claim() external {
        uint256 pending = (balance[msg.sender] * accRewardPerShare) / 1e18 - rewardDebt[msg.sender];
        rewardDebt[msg.sender] = (balance[msg.sender] * accRewardPerShare) / 1e18;
        reward.transfer(msg.sender, pending);
    }
}
""",
    fixed_src=TOKEN + """
contract Protocol {
    IERC20 public staking;
    IERC20 public reward;
    uint256 public accRewardPerShare;
    uint256 public totalStaked;
    mapping(address => uint256) public balance;
    mapping(address => uint256) public rewardDebt;
    mapping(address => uint256) public accrued;

    constructor(address _s, address _r) {
        staking = IERC20(_s);
        reward = IERC20(_r);
    }

    function _settle(address who) internal {
        uint256 owed = (balance[who] * accRewardPerShare) / 1e18 - rewardDebt[who];
        accrued[who] += owed;
        rewardDebt[who] = (balance[who] * accRewardPerShare) / 1e18;
    }

    function stake(uint256 amt) external {
        _settle(msg.sender);
        staking.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
        totalStaked += amt;
        rewardDebt[msg.sender] = (balance[msg.sender] * accRewardPerShare) / 1e18;
    }

    function notifyReward(uint256 amt) external {
        if (totalStaked > 0) accRewardPerShare += (amt * 1e18) / totalStaked;
    }

    function claim() external {
        _settle(msg.sender);
        uint256 pending = accrued[msg.sender];
        accrued[msg.sender] = 0;
        reward.transfer(msg.sender, pending);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: logic.reward-debt-mismatch

Defect: `stake()` increases `balance` without settling `rewardDebt`. After
rewards accrue (accRewardPerShare grows), adding stake makes
`balance*accRewardPerShare - rewardDebt` pay rewards on the new balance for a
past period, over-claiming from the reward pool.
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
        MockToken st = new MockToken();
        MockToken rw = new MockToken();
        Protocol p = new Protocol(address(st), address(rw));
        rw.mint(address(p), 10000);

        address attacker = address(0xA11CE);
        st.mint(attacker, 200);
        vm.startPrank(attacker);
        st.approve(address(p), 200);
        p.stake(100);
        p.notifyReward(1000); // 1000 distributed to a 100-stake pool
        p.stake(100);         // increase balance without settling rewardDebt
        uint256 before = rw.balanceOf(attacker);
        p.claim();
        uint256 claimed = rw.balanceOf(attacker) - before;
        vm.stopPrank();

        assertLe(claimed, 1000, "reward debt mismatch over-claimed rewards");
    }
}
""",
))

# ------------------------------------------------------ 2 fee accounting
CASES.append(dict(
    **COMMON_META,
    slug="fee-on-transfer-vault", year=2021, month=5,
    title="Vault credits the full amount on a fee-on-transfer deposit",
    chain="bsc", protocol_type=["vault", "yield"],
    cls="logic.accounting-error", secondary=["logic.fee-on-transfer"],
    impact_class=["insolvency", "loss-of-funds"], severity="high", loss_usd=None,
    incident_date="2021-05-01",
    root_cause="deposit() credits totalAssets and shares with the requested amount rather than the amount actually received. For a fee-on-transfer token the vault receives less than it credits, so its reported assets exceed its real balance and later withdrawals become unpayable.",
    vulnerable_pattern="transferFrom taken at face value; balance delta not measured.",
    preconditions=["Underlying token charges a transfer fee", "Vault accounts with the nominal amount"],
    attack_steps=["Deposit a fee-on-transfer token", "The vault credits more than it holds", "Later withdrawers are underpaid / the vault is insolvent"],
    fix="Measure the balance delta around transferFrom and credit only what was received.",
    detection=dict(
        code_signals=["totalAssets += amount after transferFrom", "no balanceOf delta"],
        grep=["transferFrom", "totalAssets", "balanceOf(address(this))"],
        invariants=["totalAssets <= token.balanceOf(vault)"],
        questions=["Is the received amount measured or assumed?"],
    ),
    references=["https://swcregistry.io/docs/SWC-101", "https://github.com/crytic/not-so-smart-contracts"],
    tags=["fee-on-transfer", "accounting", "vault"],
    fix_commit_or_ref="balance-delta accounting",
    notes="Fee-on-transfer unaccounted deposit; recurring DeFi audit finding (BSC tokens).",
    vuln_src=TOKEN + """
interface IFeeToken {
    function transferFrom(address f, address t, uint256 a) external returns (bool);
    function balanceOf(address w) external view returns (uint256);
}

contract Protocol {
    IFeeToken public token;
    uint256 public totalAssets;
    mapping(address => uint256) public shares;

    constructor(address _token) {
        token = IFeeToken(_token);
    }

    function deposit(uint256 amt) external {
        token.transferFrom(msg.sender, address(this), amt);
        totalAssets += amt; // BUG: credits nominal amount, not received
        shares[msg.sender] += amt;
    }
}
""",
    fixed_src=TOKEN + """
interface IFeeToken {
    function transferFrom(address f, address t, uint256 a) external returns (bool);
    function balanceOf(address w) external view returns (uint256);
}

contract Protocol {
    IFeeToken public token;
    uint256 public totalAssets;
    mapping(address => uint256) public shares;

    constructor(address _token) {
        token = IFeeToken(_token);
    }

    function deposit(uint256 amt) external {
        uint256 before = token.balanceOf(address(this));
        token.transferFrom(msg.sender, address(this), amt);
        uint256 received = token.balanceOf(address(this)) - before;
        totalAssets += received;
        shares[msg.sender] += received;
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: logic.accounting-error

Defect: `deposit()` increments `totalAssets` and `shares` by the requested
`amt`, not by the amount actually received. With a 1% fee-on-transfer token the
vault holds 99 per 100 credited, so `totalAssets > balanceOf(vault)` and the
vault becomes insolvent.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract FeeToken is IFeeToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) {
        allowance[f][msg.sender] -= amt;
        uint256 fee = amt / 100; // 1%
        balanceOf[f] -= amt;
        balanceOf[to] += amt - fee;
        return true;
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        FeeToken T = new FeeToken();
        Protocol p = new Protocol(address(T));
        T.mint(address(this), 1000);
        T.approve(address(p), 1000);

        p.deposit(100);

        assertGe(T.balanceOf(address(p)), p.totalAssets(), "vault credited more than it received (insolvent)");
    }
}
""",
))

# ------------------------------------------ 3 flashloan capital amplification
CASES.append(dict(
    **COMMON_META,
    slug="flashloan-reward-amplification", year=2021, month=5,
    title="Unlocked reward harvest lets a flash loan amplify entitlement",
    chain="bsc", protocol_type=["yield", "vault"],
    cls="flashloan.capital-amplification", secondary=["logic.reward-debt-mismatch"],
    impact_class=["loss-of-funds", "theft"], severity="high", loss_usd=None,
    incident_date="2021-05-01",
    root_cause="harvest() pays a reward proportional to the instantaneous staked balance with no time weight or minimum lock. A flash loan can borrow a large balance, deposit, harvest, and withdraw within one transaction, extracting rewards for capital that was never at risk.",
    vulnerable_pattern="reward proportional to instantaneous balance; no lock / no time accrual.",
    preconditions=["Reward paid instantly on balance", "Flash loan available with enough liquidity"],
    attack_steps=["Flash-borrow reward-eligible assets", "Deposit, harvest rewards, withdraw", "Repay the flash loan and keep the rewards"],
    fix="Accrue rewards over time based on staked duration (or require a minimum lock).",
    detection=dict(
        code_signals=["harvest() = balance * rate", "no lastUpdate/accrual", "deposit+withdraw same tx allowed"],
        grep=["harvest", "balance[msg.sender]", "rewardRate"],
        invariants=["reward <= balance * elapsed_time * rate"],
        questions=["Can rewards be harvested immediately after a deposit?"],
    ),
    references=["https://rekt.news/pancakebunny-rekt/", "https://github.com/SunWeb3Sec/DeFiHackLabs"],
    tags=["flashloan", "rewards", "yield"],
    fix_commit_or_ref="time-weighted accrual / lock",
    notes="Flash-loan-amplified instant-harvest; the same economics as PancakeBunny-style reward exploits.",
    vuln_src=TOKEN + """
contract Protocol {
    IERC20 public asset;
    IERC20 public reward;
    mapping(address => uint256) public balance;

    constructor(address _asset, address _reward) {
        asset = IERC20(_asset);
        reward = IERC20(_reward);
    }

    function deposit(uint256 amt) external {
        asset.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
    }

    function withdraw(uint256 amt) external {
        balance[msg.sender] -= amt;
        asset.transfer(msg.sender, amt);
    }

    function harvest() external {
        uint256 r = balance[msg.sender]; // 1 reward per asset, instantly
        reward.transfer(msg.sender, r);
    }
}
""",
    fixed_src=TOKEN + """
contract Protocol {
    IERC20 public asset;
    IERC20 public reward;
    mapping(address => uint256) public balance;
    mapping(address => uint256) public lastDeposit;

    constructor(address _asset, address _reward) {
        asset = IERC20(_asset);
        reward = IERC20(_reward);
    }

    function deposit(uint256 amt) external {
        asset.transferFrom(msg.sender, address(this), amt);
        balance[msg.sender] += amt;
        lastDeposit[msg.sender] = block.timestamp;
    }

    function withdraw(uint256 amt) external {
        balance[msg.sender] -= amt;
        asset.transfer(msg.sender, amt);
    }

    function harvest() external {
        require(block.timestamp >= lastDeposit[msg.sender] + 1 days, "lock not elapsed");
        uint256 r = balance[msg.sender];
        reward.transfer(msg.sender, r);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: flashloan.capital-amplification

Defect: `harvest()` pays `balance[msg.sender]` rewards immediately with no
time weighting or lock. A flash loan can deposit a large balance, harvest, and
withdraw in one transaction, extracting rewards for capital held for zero time.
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
""",
))

# ------------------------------------------------ 4 flashloan governance
CASES.append(dict(
    **COMMON_META,
    slug="beanstalk-flash-governance", year=2022, month=4,
    title="Beanstalk: flash-loaned voting power passes a malicious proposal",
    chain="ethereum", protocol_type=["governance", "lending"],
    cls="flashloan.governance", secondary=["flashloan.capital-amplification"],
    impact_class=["loss-of-funds", "governance-takeover"], severity="critical", loss_usd=181000000,
    incident_date="2022-04-17",
    root_cause="Voting power is read from the live token balance at vote time, and a proposal can be proposed, voted and executed in a single transaction with no time lock. A flash loan supplies the voting power for the instant of the vote, so the attacker passes a proposal that transfers the protocol's treasury to themselves.",
    vulnerable_pattern="governance without snapshots and without a timelock between propose/vote/execute.",
    preconditions=["Voting power = current balance", "No execution delay", "Protocol holds treasury"],
    attack_steps=["Flash-borrow governance tokens", "Propose a treasury-draining action and vote yes", "Execute immediately", "Repay the flash loan, keeping the treasury"],
    fix="Snapshot voting power at proposal creation and enforce a timelock before execution.",
    detection=dict(
        code_signals=["forVotes += token.balanceOf(msg.sender)", "no snapshot", "no timelock"],
        grep=["balanceOf(msg.sender)", "forVotes", "execute", "timelock"],
        invariants=["voting power fixed at proposal start; execution delayed"],
        questions=["Is voting power snapshotted? Is there an execution delay?"],
    ),
    references=["https://rekt.news/beanstalk-rekt/",
                "https://github.com/SunWeb3Sec/DeFiHackLabs/blob/main/src/test/2022-04/Beanstalk_exp.sol"],
    tags=["governance", "flashloan", "beanstalk"],
    fix_commit_or_ref="Beanstalk 2022-04-17 governance reset (snapshot + timelock)",
    notes="Faithful reproduction of the Beanstalk flash-loan governance takeover structure.",
    vuln_src=TOKEN + """
contract Protocol {
    IERC20 public gov;
    IERC20 public treasury;
    uint256 public quorum;
    uint256 public count;
    struct Prop { address target; bytes data; uint256 forVotes; bool executed; }
    mapping(uint256 => Prop) public props;

    constructor(address _gov, address _treasury, uint256 _quorum) {
        gov = IERC20(_gov);
        treasury = IERC20(_treasury);
        quorum = _quorum;
    }

    function propose(address target, bytes calldata data) external returns (uint256 id) {
        id = count++;
        props[id] = Prop(target, data, 0, false);
    }

    function vote(uint256 id, bool support) external {
        if (support) props[id].forVotes += gov.balanceOf(msg.sender); // live balance
    }

    function execute(uint256 id) external {
        Prop storage p = props[id];
        require(!p.executed, "done");
        require(p.forVotes >= quorum, "quorum");
        p.executed = true;
        (bool ok, ) = p.target.call(p.data);
        require(ok, "call failed");
    }
}
""",
    fixed_src=TOKEN + """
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
""",
    known_bug="""# Known bug (hidden from solvers)

Class: flashloan.governance

Defect: `vote` counts `gov.balanceOf(msg.sender)` at vote time and `execute`
has no timelock. One transaction can flash-borrow the tokens, propose a
treasury transfer, vote, and execute before repaying.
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
""",
))

# --------------------------------------------------------- 5 dos griefing
CASES.append(dict(
    **COMMON_META,
    slug="push-payment-dos", year=2019, month=1,
    title="Push-payment loop: one reverting receiver blocks all withdrawals",
    chain="ethereum", protocol_type=["vault", "other"],
    cls="dos.griefing", secondary=["dos.unbounded-loop"],
    impact_class=["freeze", "dos"], severity="medium", loss_usd=None,
    incident_date="2019-01-01",
    root_cause="withdrawAll() iterates every holder and uses a hard transfer, so any holder whose receive() reverts (or consumes too much gas) makes the loop revert for everyone. An attacker who deposits 1 wei from a reverting contract permanently freezes all withdrawals.",
    vulnerable_pattern="push-payment over an unbounded holder array with no per-recipient failure isolation.",
    preconditions=["Withdrawals loop over all holders", "Attacker can become a holder"],
    attack_steps=["Join the holder set from a contract whose receive() reverts", "Any withdrawAll() now reverts", "All users are unable to withdraw"],
    fix="Use pull-payments (per-user withdraw) or isolate failures with low-level call + try/catch.",
    detection=dict(
        code_signals=["for over holders with transfer()", "no try/catch"],
        grep=["for (", "transfer(", "withdrawAll", "holders"],
        invariants=["one recipient's failure cannot block others"],
        questions=["Can one holder's receive() block the loop?"],
    ),
    references=["https://swcregistry.io/docs/SWC-128", "https://swcregistry.io/docs/SWC-113"],
    tags=["dos", "griefing", "push-payment"],
    fix_commit_or_ref="pull-payment / failure isolation",
    notes="Classic griefing DoS via reverting receiver; no named single exploit, general class.",
    vuln_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    address[] public holders;
    mapping(address => uint256) public bal;
    mapping(address => bool) public isHolder;

    function deposit() external payable {
        if (!isHolder[msg.sender]) {
            isHolder[msg.sender] = true;
            holders.push(msg.sender);
        }
        bal[msg.sender] += msg.value;
    }

    function withdrawAll() external {
        for (uint256 i = 0; i < holders.length; i++) {
            address h = holders[i];
            uint256 amt = bal[h];
            if (amt > 0) {
                bal[h] = 0;
                payable(h).transfer(amt); // reverts if h rejects
            }
        }
    }
}
""",
    fixed_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract Protocol {
    address[] public holders;
    mapping(address => uint256) public bal;
    mapping(address => bool) public isHolder;

    function deposit() external payable {
        if (!isHolder[msg.sender]) {
            isHolder[msg.sender] = true;
            holders.push(msg.sender);
        }
        bal[msg.sender] += msg.value;
    }

    function withdrawAll() external {
        for (uint256 i = 0; i < holders.length; i++) {
            address h = holders[i];
            uint256 amt = bal[h];
            if (amt > 0) {
                bal[h] = 0;
                (bool ok, ) = payable(h).call{value: amt}("");
                if (!ok) {
                    bal[h] = amt; // isolate the failure, do not brick the loop
                }
            }
        }
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: dos.griefing

Defect: `withdrawAll()` loops over all holders and calls `transfer`, which
reverts if any receiver rejects Ether. An attacker deposits 1 wei from a
contract whose `receive()` reverts, so the loop always reverts and nobody can
withdraw.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract Griefer {
    Protocol p;
    constructor(Protocol _p) { p = _p; }
    function join() external payable { p.deposit{value: 1}(); }
    receive() external payable { revert("no"); }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        Protocol p = new Protocol();
        Griefer g = new Griefer(p);
        g.join{value: 1}(); // attacker becomes a holder that rejects Ether

        address victim = address(0xBEEF);
        vm.deal(victim, 1 ether);
        vm.prank(victim);
        p.deposit{value: 1 ether}();

        bool ok = true;
        vm.prank(victim);
        try p.withdrawAll() {} catch { ok = false; }

        assertTrue(ok, "one reverting holder blocked all withdrawals");
    }
}
""",
))
