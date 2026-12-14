# App-layer and incentive abuse

The corpus began with on-chain exploits, but a large share of what pays in practice is off-chain
or incentive-shaped: a reward engine that trusts the client, a leaderboard that pays pro-rata to a
quantity you can buy, a game whose engine ships to the browser. These classes are first-class
records now (`incentive.*`, `game.*`, `pricing.*`, `key.*`, `authz.*`, `web.session-*`).

## The seven shapes worth checking first

1. **`incentive.unverified-volume`** — reward volume credited from records the client authored
   instead of a settled fill. Ask: does anything other than a settled fill increase volume?
2. **`incentive.farming`** — the payout curve pays a multiple of the cost of manufacturing the
   qualifying activity. Ask: what does one point cost, what does it pay, and is the pool capped?
3. **`game.client-authoritative-engine`** — deterministic game or giveaway engine runs in the
   client with forgeable input or uncapped attempts. Ask: can a script produce a submission the
   server replays to a winning score?
4. **`incentive.client-side-floor`** — slippage or min-out enforced only in the browser. Ask: if
   the client is bypassed, is any floor still enforced server-side?
5. **`incentive.promo-credit-conflation`** — promo credit announced or documented as cash.
6. **`pricing.spot-only-valuation`** — valuation from one pool's spot quote with no averaging,
   gating a benefit. Ask: how much capital moves the price, and what does the moved price unlock?
7. **`authz.unbound-payment-authorization`** — the payer's authorisation omits fee, recipient or
   settlement terms, so the submitter decides them. Ask: what exactly does the payer sign?

Plus two that keep recurring around wallets and sessions:

- **`key.signature-derived-key`** — spending key derived from a signature over a fixed message any
  counterparty can request. Key material must never come from something a third party can ask for.
- **`web.session-not-revoked`** — no server-side session id, so logout revokes nothing. Check
  whether an old token still authenticates, and whether any state change is reachable by `GET`.

## How to hunt them

- Enumerate every endpoint that **writes** something a reward reads. The bug is always on the
  write, never the read.
- For every quantity that pays: compute cost-to-manufacture versus payout. If the ratio is above 1,
  it is a finding regardless of code quality.
- For every value the client sends that the server acts on: ask what the server re-derives.
  Anything re-derived is safe; anything trusted is a candidate.
- Two throwaway accounts, no deposits, and a written cost model. Most of these are provable with
  arithmetic and one request, not with an exploit.

## Evidence standard

A record needs a pasted request/response or a fork run, plus the economics: what a unit of abuse
costs and what it pays. "This looks client-trusted" is not a finding; "one request moved reward
volume by $1,000 and the volume bonus paid $5" is.
