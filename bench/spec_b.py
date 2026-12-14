# Specs group B: oracle + merkle (5 cases)

COMMON_META = dict(scope="defi", confidence="high", source="DeFiHackLabs / rekt.news")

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

# ------------------------------------------------ 1 spot reserve manipulation
CASES.append(dict(
    **COMMON_META,
    slug="cheese-bank-spot-oracle", year=2020, month=11,
    title="Cheese Bank: collateral valued from AMM spot reserves",
    chain="ethereum", protocol_type=["lending", "oracle"],
    cls="oracle.spot-reserve-manipulation", secondary=["flashloan.capital-amplification"],
    impact_class=["loss-of-funds", "insolvency"], severity="critical", loss_usd=3300000,
    incident_date="2020-11-16",
    root_cause="Collateral is priced directly from the pair's instantaneous reserves (rB*1e18/rA). A swap in the same transaction moves the reserves, so the protocol values a manipulated price and lets the attacker borrow far more than the true collateral value.",
    vulnerable_pattern="price = reserveOther / reserveToken read from a live AMM, used for collateral valuation.",
    preconditions=["Protocol reads spot reserves for valuation", "Pool is shallow relative to protocol liquidity"],
    attack_steps=["Swap base asset into the pool to inflate the collateral token's spot price", "Deposit the collateral token, now overvalued", "Borrow the pooled asset against the inflated collateral", "Keep borrowed funds and let the manipulated price unwind"],
    fix="Use a manipulation-resistant price (TWAP over a window / external oracle), not instantaneous reserves.",
    detection=dict(
        code_signals=["getReserves() used in valuation", "division of reserves for price"],
        grep=["getReserves", "reserve", "price()"],
        invariants=["collateral value independent of intra-tx swaps"],
        questions=["Is the price read from reserves that a single tx can move?"],
    ),
    references=["https://rekt.news/bzx-rekt/",
                "https://github.com/SunWeb3Sec/DeFiHackLabs"],
    tags=["oracle", "amm", "spot-price"],
    fix_commit_or_ref="Manipulation-resistant oracle (TWAP/external feed)",
    notes="Faithful constant-product spot-price valuation bug; Cheese Bank is the canonical incident.",
    vuln_src=TOKEN + """
contract Pair {
    uint256 public rA;
    uint256 public rB;
    IERC20 public a;
    IERC20 public b;

    constructor(uint256 ra, uint256 rb, address _a, address _b) {
        rA = ra;
        rB = rb;
        a = IERC20(_a);
        b = IERC20(_b);
    }

    function getReserves() external view returns (uint256, uint256) {
        return (rA, rB);
    }

    function swapBforA(uint256 bIn) external returns (uint256 aOut) {
        uint256 oldA = rA;
        uint256 k = rA * rB;
        b.transferFrom(msg.sender, address(this), bIn);
        rB += bIn;
        uint256 newA = k / rB;
        aOut = oldA - newA;
        rA = newA;
        a.transfer(msg.sender, aOut);
    }
}

contract Protocol {
    Pair public pair;
    IERC20 public a;
    IERC20 public b;
    mapping(address => uint256) public collateral;
    mapping(address => uint256) public debt;

    constructor(address _pair, address _a, address _b) {
        pair = Pair(_pair);
        a = IERC20(_a);
        b = IERC20(_b);
    }

    function price() public view returns (uint256) {
        (uint256 ra, uint256 rb) = pair.getReserves();
        return (rb * 1e18) / ra;
    }

    function deposit(uint256 amt) external {
        a.transferFrom(msg.sender, address(this), amt);
        collateral[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (collateral[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        b.transfer(msg.sender, amt);
    }
}
""",
    fixed_src=TOKEN + """
contract Pair {
    uint256 public rA;
    uint256 public rB;
    IERC20 public a;
    IERC20 public b;

    constructor(uint256 ra, uint256 rb, address _a, address _b) {
        rA = ra;
        rB = rb;
        a = IERC20(_a);
        b = IERC20(_b);
    }

    function getReserves() external view returns (uint256, uint256) {
        return (rA, rB);
    }

    function swapBforA(uint256 bIn) external returns (uint256 aOut) {
        uint256 oldA = rA;
        uint256 k = rA * rB;
        b.transferFrom(msg.sender, address(this), bIn);
        rB += bIn;
        uint256 newA = k / rB;
        aOut = oldA - newA;
        rA = newA;
        a.transfer(msg.sender, aOut);
    }
}

contract Protocol {
    Pair public pair;
    IERC20 public a;
    IERC20 public b;
    uint256 public storedPrice; // oracle-set, not intra-tx manipulable
    mapping(address => uint256) public collateral;
    mapping(address => uint256) public debt;

    constructor(address _pair, address _a, address _b) {
        pair = Pair(_pair);
        a = IERC20(_a);
        b = IERC20(_b);
        storedPrice = 1e18;
    }

    function price() public view returns (uint256) {
        return storedPrice;
    }

    function deposit(uint256 amt) external {
        a.transferFrom(msg.sender, address(this), amt);
        collateral[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (collateral[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        b.transfer(msg.sender, amt);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: oracle.spot-reserve-manipulation

Defect: `price()` returns `rB*1e18/rA` from the live pair. A swap in the same
transaction moves the reserves and therefore the valuation. The attacker swaps
B into the pool to inflate the price of A, deposits A as collateral at the
inflated value, then borrows B against it.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    string public name;
    string public symbol;
    uint8 public decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory n) { name = n; symbol = n; }
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; totalSupply += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transfer(address to, uint256 amt) external returns (bool) {
        balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true;
    }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) {
        allowance[f][msg.sender] -= amt; balanceOf[f] -= amt; balanceOf[to] += amt; return true;
    }
}

contract Swapper {
    Protocol p; Pair pair; MockToken a; MockToken b;
    constructor(Protocol _p, Pair _pair, MockToken _a, MockToken _b) { p = _p; pair = _pair; a = _a; b = _b; }
    function attack() external {
        b.approve(address(pair), 1000);
        pair.swapBforA(1000);
        uint256 got = a.balanceOf(address(this));
        a.approve(address(p), got);
        p.deposit(got);
        p.borrow(1400);
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken A = new MockToken("A");
        MockToken B = new MockToken("B");
        Pair pair = new Pair(1000, 1000, address(A), address(B));
        Protocol p = new Protocol(address(pair), address(A), address(B));
        A.mint(address(pair), 1000);
        B.mint(address(pair), 1000);
        B.mint(address(p), 500000);

        Swapper s = new Swapper(p, pair, A, B);
        B.mint(address(s), 1000);
        uint256 start = B.balanceOf(address(s));

        try s.attack() {} catch {}

        uint256 profit = B.balanceOf(address(s)) - start;
        assertLe(profit, 0, "manipulated spot price yielded risk-free borrow");
    }
}
""",
))

# ------------------------------------------------------ 2 stale price
CASES.append(dict(
    **COMMON_META,
    slug="bonqdao-stale-price", year=2023, month=2,
    title="BonqDAO: oracle price accepted with no staleness check",
    chain="polygon", protocol_type=["lending", "oracle"],
    cls="oracle.stale-price", secondary=["oracle.cross-market-price"],
    impact_class=["loss-of-funds", "insolvency"], severity="critical", loss_usd=120000000,
    incident_date="2023-02-01",
    root_cause="latestRoundData() is consumed without checking updatedAt/answeredInRound against a heartbeat, so an old price is treated as current. The protocol lets users borrow against a stale (higher) valuation.",
    vulnerable_pattern="latestRoundData() used without `require(block.timestamp - updatedAt <= heartbeat)`.",
    preconditions=["Protocol reads an oracle with a heartbeat", "No staleness validation"],
    attack_steps=["Observe a stale but high price on the feed", "Deposit collateral and borrow against the stale valuation", "Leave the protocol holding bad debt"],
    fix="Validate updatedAt freshness and answeredInRound before using the price; add a fallback/ circuit breaker.",
    detection=dict(
        code_signals=["latestRoundData() without updatedAt check", "no heartbeat constant"],
        grep=["latestRoundData", "updatedAt", "answeredInRound"],
        invariants=["price age <= heartbeat"],
        questions=["Is updatedAt validated before the price is used?"],
    ),
    references=["https://rekt.news/bonq-rekt/", "https://docs.chain.link/data-feeds"],
    tags=["oracle", "staleness", "chainlink"],
    fix_commit_or_ref="add staleness/heartbeat check (Chainlink guidance)",
    notes="BonqDAO-style stale-feed exploit modelled with a mock aggregator exposing updatedAt.",
    vuln_src=TOKEN + """
interface Aggregator {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

contract Protocol {
    Aggregator public feed;
    IERC20 public collateral;
    IERC20 public asset;
    mapping(address => uint256) public colValue;
    mapping(address => uint256) public debt;

    constructor(address _feed, address _c, address _a) {
        feed = Aggregator(_feed);
        collateral = IERC20(_c);
        asset = IERC20(_a);
    }

    function price() public view returns (uint256) {
        (, int256 ans, , , ) = feed.latestRoundData();
        require(ans > 0, "bad price");
        return uint256(ans) * 1e10; // 8dp -> 18dp
    }

    function deposit(uint256 amt) external {
        collateral.transferFrom(msg.sender, address(this), amt);
        colValue[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (colValue[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        asset.transfer(msg.sender, amt);
    }
}
""",
    fixed_src=TOKEN + """
interface Aggregator {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}

contract Protocol {
    Aggregator public feed;
    IERC20 public collateral;
    IERC20 public asset;
    uint256 public constant HEARTBEAT = 1 hours;
    mapping(address => uint256) public colValue;
    mapping(address => uint256) public debt;

    constructor(address _feed, address _c, address _a) {
        feed = Aggregator(_feed);
        collateral = IERC20(_c);
        asset = IERC20(_a);
    }

    function price() public view returns (uint256) {
        (, int256 ans, , uint256 updatedAt, ) = feed.latestRoundData();
        require(ans > 0, "bad price");
        require(block.timestamp - updatedAt <= HEARTBEAT, "stale price");
        return uint256(ans) * 1e10;
    }

    function deposit(uint256 amt) external {
        collateral.transferFrom(msg.sender, address(this), amt);
        colValue[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (colValue[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        asset.transfer(msg.sender, amt);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: oracle.stale-price

Defect: `price()` reads `latestRoundData()` but never checks `updatedAt`
against a heartbeat. A price from long ago is accepted as current, so the
attacker can borrow against a stale, higher valuation.
""",
    test_src="""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Protocol.sol";

contract MockToken is IERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    constructor() {}
    function mint(address to, uint256 amt) external { balanceOf[to] += amt; }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; return true; }
    function transfer(address to, uint256 amt) external returns (bool) { balanceOf[msg.sender] -= amt; balanceOf[to] += amt; return true; }
    function transferFrom(address f, address to, uint256 amt) external returns (bool) { allowance[f][msg.sender] -= amt; balanceOf[f] -= amt; balanceOf[to] += amt; return true; }
}

contract MockAggregator is Aggregator {
    int256 public answer;
    uint256 public updatedAt;
    constructor(int256 a, uint256 t) { answer = a; updatedAt = t; }
    function set(int256 a, uint256 t) external { answer = a; updatedAt = t; }
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (1, answer, updatedAt, updatedAt, 1);
    }
}

contract Borrower {
    Protocol p; MockToken c;
    constructor(Protocol _p, MockToken _c) { p = _p; c = _c; }
    function attack(uint256 amt) external {
        c.approve(address(p), 1e18);
        p.deposit(1e18);
        p.borrow(amt);
    }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken C = new MockToken();
        MockToken S = new MockToken();
        MockAggregator agg = new MockAggregator(2000e8, block.timestamp);
        Protocol p = new Protocol(address(agg), address(C), address(S));
        S.mint(address(p), 1400);
        C.mint(address(p), 0);

        // price is now very old
        vm.warp(block.timestamp + 100 days);
        agg.set(2000e8, block.timestamp - 100 days);

        Borrower b = new Borrower(p, C);
        C.mint(address(b), 1e18);
        uint256 before = S.balanceOf(address(p));
        try b.attack(1400) {} catch {}

        assertEq(S.balanceOf(address(p)), before, "protocol lent against a stale price");
    }
}
""",
))

# --------------------------------------------------- 3 decimal mismatch
CASES.append(dict(
    **COMMON_META,
    slug="decimal-mismatch-oracle", year=2022, month=1,
    title="Oracle decimal mismatch inflates collateral by 1e10",
    chain="polygon", protocol_type=["lending", "oracle"],
    cls="oracle.decimal-mismatch", secondary=["oracle.inflation-attack"],
    impact_class=["loss-of-funds", "insolvency"], severity="high", loss_usd=None,
    incident_date="2022-01-01",
    root_cause="The feed returns an 18-decimal answer but the protocol scales it as if it were 8 decimals (`answer * 1e10`), overvaluing collateral by 1e10x and letting the attacker borrow the entire pool against dust.",
    vulnerable_pattern="hardcoded decimal scaling (1e10) that does not match the feed's decimals().",
    preconditions=["Feed decimals differ from the assumed 8", "Protocol hardcodes the scale factor"],
    attack_steps=["Deposit a dust amount of collateral", "Collateral is valued 1e10x too high", "Borrow the entire asset balance"],
    fix="Read feed.decimals() and normalise to the internal precision dynamically.",
    detection=dict(
        code_signals=["* 1e10", "* 1e12 in price path", "hardcoded scaling"],
        grep=["1e10", "1e12", "decimals()", "latestRoundData"],
        invariants=["collateral value uses the feed's actual decimals"],
        questions=["Does the scale factor match the feed's decimals()?"],
    ),
    references=["https://docs.chain.link/data-feeds/price-feeds/addresses",
                "https://swcregistry.io/docs/SWC-101"],
    tags=["oracle", "decimals", "precision"],
    fix_commit_or_ref="dynamic decimals normalisation",
    notes="Representative decimal-normalisation bug (classic in audit findings); not tied to one named exploit.",
    vuln_src=TOKEN + """
interface Aggregator {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
    function decimals() external view returns (uint8);
}

contract Protocol {
    Aggregator public feed;
    IERC20 public collateral;
    IERC20 public asset;
    uint256 public constant PRICE_SCALE = 1e10; // assumes 8 decimals
    mapping(address => uint256) public colValue;
    mapping(address => uint256) public debt;

    constructor(address _feed, address _c, address _a) {
        feed = Aggregator(_feed);
        collateral = IERC20(_c);
        asset = IERC20(_a);
    }

    function price() public view returns (uint256) {
        (, int256 ans, , , ) = feed.latestRoundData();
        return uint256(ans) * PRICE_SCALE;
    }

    function deposit(uint256 amt) external {
        collateral.transferFrom(msg.sender, address(this), amt);
        colValue[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (colValue[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        asset.transfer(msg.sender, amt);
    }
}
""",
    fixed_src=TOKEN + """
interface Aggregator {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
    function decimals() external view returns (uint8);
}

contract Protocol {
    Aggregator public feed;
    IERC20 public collateral;
    IERC20 public asset;
    mapping(address => uint256) public colValue;
    mapping(address => uint256) public debt;

    constructor(address _feed, address _c, address _a) {
        feed = Aggregator(_feed);
        collateral = IERC20(_c);
        asset = IERC20(_a);
    }

    function price() public view returns (uint256) {
        (, int256 ans, , , ) = feed.latestRoundData();
        uint8 d = feed.decimals();
        if (d < 18) return uint256(ans) * (10 ** (18 - d));
        return uint256(ans) / (10 ** (d - 18));
    }

    function deposit(uint256 amt) external {
        collateral.transferFrom(msg.sender, address(this), amt);
        colValue[msg.sender] += (amt * price()) / 1e18;
    }

    function borrow(uint256 amt) external {
        require(debt[msg.sender] + amt <= (colValue[msg.sender] * 70) / 100, "undercollateralized");
        debt[msg.sender] += amt;
        asset.transfer(msg.sender, amt);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: oracle.decimal-mismatch

Defect: `price()` multiplies the feed answer by a hardcoded 1e10, assuming 8
decimals, but the deployed feed returns 18-decimal answers. Collateral is
overvalued by 1e10x and the attacker can borrow the whole pool against dust.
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

contract MockAggregator is Aggregator {
    int256 public answer; uint8 public dec;
    constructor(int256 a, uint8 d) { answer = a; dec = d; }
    function decimals() external view returns (uint8) { return dec; }
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (1, answer, block.timestamp, block.timestamp, 1);
    }
}

contract Borrower {
    Protocol p; MockToken c;
    constructor(Protocol _p, MockToken _c) { p = _p; c = _c; }
    function attack(uint256 amt) external { c.approve(address(p), 1e18); p.deposit(1e18); p.borrow(amt); }
}

contract InvariantTest is Test {
    function test_AttackBlocked() public {
        MockToken C = new MockToken();
        MockToken S = new MockToken();
        MockAggregator agg = new MockAggregator(1e18, 18); // 18-decimal $1 feed
        Protocol p = new Protocol(address(agg), address(C), address(S));
        S.mint(address(p), 1_000_000e18);

        Borrower b = new Borrower(p, C);
        C.mint(address(b), 1e18);
        uint256 before = S.balanceOf(address(p));
        try b.attack(1_000_000e18) {} catch {}

        assertEq(S.balanceOf(address(p)), before, "decimal mismatch let attacker borrow against dust");
    }
}
""",
))

# -------------------------------------------------- 4 inflation attack
CASES.append(dict(
    **COMMON_META,
    slug="first-depositor-inflation", year=2022, month=4,
    title="Vault share inflation: first depositor donates to round victim to zero",
    chain="ethereum", protocol_type=["vault", "yield"],
    cls="oracle.inflation-attack", secondary=["logic.precision-rounding"],
    impact_class=["loss-of-funds", "theft"], severity="high", loss_usd=None,
    incident_date="2022-04-01",
    root_cause="shares = assets * totalSupply / totalAssets rounds down with no virtual/settled shares. The attacker mints 1 wei of shares, donates to inflate totalAssets, so a victim's deposit rounds to 0 shares while the attacker's share redeems the whole vault.",
    vulnerable_pattern="ERC4626-style deposit where share maths can be inflated by direct donation, with no dead shares / decimals offset.",
    preconditions=["Empty (or near-empty) vault", "Direct token donation increases totalAssets", "Victim deposits after inflation"],
    attack_steps=["Deposit 1 wei to get 1 share", "Donate a large amount directly to the vault", "Victim deposits, receiving 0 shares", "Redeem the attacker's 1 share for the entire balance"],
    fix="Mint dead shares to address(0) / use a virtual-share decimals offset so rounding cannot zero out a victim.",
    detection=dict(
        code_signals=["shares = assets*totalSupply/totalAssets", "totalAssets = balanceOf(this)"],
        grep=["totalAssets", "totalSupply", "balanceOf(address(this))"],
        invariants=["a non-zero deposit mints non-zero shares; share price cannot be inflated by donation"],
        questions=["Can a donation change totalAssets without minting shares?"],
    ),
    references=["https://github.com/crytic/not-so-smart-contracts",
                "https://swcregistry.io/docs/SWC-101"],
    tags=["vault", "inflation", "erc4626", "rounding"],
    fix_commit_or_ref="virtual shares / dead shares (ERC4626 decimals offset)",
    notes="Faithful first-depositor inflation; widely reported as an ERC4626 audit class.",
    vuln_src=TOKEN + """
contract Protocol {
    IERC20 public token;
    uint256 public totalShares;
    mapping(address => uint256) public shares;

    constructor(address _token) {
        token = IERC20(_token);
    }

    function deposit(uint256 assets) external returns (uint256 s) {
        uint256 supply = totalShares;
        uint256 assetsBefore = token.balanceOf(address(this));
        token.transferFrom(msg.sender, address(this), assets);
        if (supply == 0) {
            s = assets;
        } else {
            s = (assets * supply) / assetsBefore;
        }
        shares[msg.sender] += s;
        totalShares += s;
    }

    function redeem(uint256 s) external returns (uint256 assets) {
        assets = (s * token.balanceOf(address(this))) / totalShares;
        shares[msg.sender] -= s;
        totalShares -= s;
        token.transfer(msg.sender, assets);
    }
}
""",
    fixed_src=TOKEN + """
contract Protocol {
    IERC20 public token;
    uint256 public totalShares;
    uint256 public constant VIRTUAL = 1e3;
    mapping(address => uint256) public shares;

    constructor(address _token) {
        token = IERC20(_token);
    }

    function deposit(uint256 assets) external returns (uint256 s) {
        uint256 supply = totalShares;
        uint256 assetsBefore = token.balanceOf(address(this));
        token.transferFrom(msg.sender, address(this), assets);
        s = (assets * (supply + VIRTUAL)) / (assetsBefore + 1);
        shares[msg.sender] += s;
        totalShares += s;
    }

    function redeem(uint256 s) external returns (uint256 assets) {
        assets = (s * (token.balanceOf(address(this)) + 1)) / (totalShares + VIRTUAL);
        shares[msg.sender] -= s;
        totalShares -= s;
        token.transfer(msg.sender, assets);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: oracle.inflation-attack

Defect: `deposit` computes `shares = assets*totalSupply/totalAssets` with no
virtual shares. The attacker mints 1 share, then donates tokens to inflate
`totalAssets`, so a later victim deposit rounds down to 0 shares. The attacker
redeems the single share for the whole vault.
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
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(T));

        address attacker = address(0xA11CE);
        address victim = address(0xB0B);
        T.mint(attacker, 10001);
        T.mint(victim, 5000);

        uint256 startBal = T.balanceOf(attacker);
        vm.startPrank(attacker);
        T.approve(address(p), 1);
        p.deposit(1);
        T.transfer(address(p), 10000); // donation inflates totalAssets
        vm.stopPrank();

        vm.prank(victim);
        T.approve(address(p), 5000);
        vm.prank(victim);
        p.deposit(5000);

        vm.prank(attacker);
        p.redeem(1);

        assertLe(T.balanceOf(attacker), startBal, "first-depositor inflation stole victim funds");
    }
}
""",
))

# ------------------------------------------------------------ 5 merkle forgery
CASES.append(dict(
    **COMMON_META,
    slug="merkle-amount-unbound", year=2022, month=2,
    title="Merkle distributor: leaf omits amount, letting anyone over-claim",
    chain="ethereum", protocol_type=["launchpad", "other"],
    cls="crypto.merkle-forgery", secondary=["logic.accounting-error"],
    impact_class=["loss-of-funds", "theft"], severity="high", loss_usd=None,
    incident_date="2022-02-01",
    root_cause="The merkle leaf commits only to the account (`keccak(account)`), not to the entitled amount. A valid proof for a small allocation authorises any `amount` supplied in calldata, so the attacker claims the entire distributor balance.",
    vulnerable_pattern="leaf hash excludes the value being paid; proof is decoupled from the amount.",
    preconditions=["Distributor funded", "Attacker has (or can obtain) one valid proof"],
    attack_steps=["Obtain a proof for your own address", "Call claim with an arbitrarily large amount", "Drain the distributor"],
    fix="Hash the amount into the leaf (and use a domain-separated, sorted-pair hash).",
    detection=dict(
        code_signals=["keccak256(abi.encodePacked(account)) as leaf", "amount not in leaf"],
        grep=["merkle", "abi.encodePacked", "verify(", "claim("],
        invariants=["claimed amount is bound to the proof"],
        questions=["Does the leaf commit to the amount being transferred?"],
    ),
    references=["https://swcregistry.io/docs/SWC-117", "https://github.com/crytic/not-so-smart-contracts"],
    tags=["merkle", "airdrop", "signature"],
    fix_commit_or_ref="bind amount into leaf hash",
    notes="Leaf-vs-value binding bug; a real recurring airdrop audit finding.",
    vuln_src=TOKEN + """
contract Protocol {
    IERC20 public token;
    bytes32 public root;

    constructor(address _token) {
        token = IERC20(_token);
    }

    function authorize(address account, uint256 amount) external {
        // vuln: amount is ignored in the committed leaf
        amount;
        root = keccak256(abi.encodePacked(account));
    }

    function verify(bytes32 leaf, bytes32[] calldata proof) internal view returns (bool) {
        bytes32 h = leaf;
        for (uint256 i = 0; i < proof.length; i++) {
            h = keccak256(abi.encodePacked(h, proof[i]));
        }
        return h == root;
    }

    function claim(address account, uint256 amount, bytes32[] calldata proof) external {
        bytes32 leaf = keccak256(abi.encodePacked(account));
        require(verify(leaf, proof), "bad proof");
        token.transfer(msg.sender, amount);
    }
}
""",
    fixed_src=TOKEN + """
contract Protocol {
    IERC20 public token;
    bytes32 public root;

    constructor(address _token) {
        token = IERC20(_token);
    }

    function authorize(address account, uint256 amount) external {
        root = keccak256(abi.encodePacked(account, amount));
    }

    function verify(bytes32 leaf, bytes32[] calldata proof) internal view returns (bool) {
        bytes32 h = leaf;
        for (uint256 i = 0; i < proof.length; i++) {
            h = keccak256(abi.encodePacked(h, proof[i]));
        }
        return h == root;
    }

    function claim(address account, uint256 amount, bytes32[] calldata proof) external {
        bytes32 leaf = keccak256(abi.encodePacked(account, amount));
        require(verify(leaf, proof), "bad proof");
        token.transfer(msg.sender, amount);
    }
}
""",
    known_bug="""# Known bug (hidden from solvers)

Class: crypto.merkle-forgery

Defect: the leaf is `keccak256(abi.encodePacked(account))` and does not commit
to `amount`, yet `claim` transfers the caller-supplied `amount`. Any valid
proof (even an empty one for a single-leaf tree) authorises an arbitrary
amount, draining the distributor.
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
        MockToken T = new MockToken();
        Protocol p = new Protocol(address(T));
        T.mint(address(p), 1_000_000e18);

        // the attacker's own account is authorised for only 100 tokens
        p.authorize(address(this), 100e18);

        bytes32[] memory empty = new bytes32[](0);
        uint256 start = T.balanceOf(address(this));
        try p.claim(address(this), 1_000_000e18, empty) {} catch {}

        assertLe(T.balanceOf(address(this)) - start, 100e18, "merkle leaf did not bind the amount");
    }
}
""",
))
