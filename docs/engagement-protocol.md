# Engagement protocol: map the whole surface before anyone is assigned a lane

Written after an engagement where the machinery worked and the *sequencing* failed. Eleven programs were under
one upgrade authority; the first six hours were spent on five of them, chosen from the vendor's documentation,
testing single-instruction authorisation. Forty-odd substitutions all held. The defect — an instruction carrying
a caller-supplied CPI payload — was in a program that documentation listed only as a name, and it was found
last, after the lanes had to be re-scoped twice.

The rules below exist to make that ordering impossible to repeat.

## 1. Enumerate by authority, not by documentation

Documentation is a map of what the vendor remembers. The authority is a map of what is deployed.

```bash
python3 tools/scout.py --rpc https://api.mainnet-beta.solana.com --dump-dir ~/.capy/work/scout \
    <PROGRAM_ID> [<PROGRAM_ID> ...] --json ~/.capy/work/scout/map.json
```

For each program it prints: loader tag, ProgramData address, **upgrade authority**, last deploy slot, ELF size and
sha256; the **instruction labels** recovered from the binary with their Anchor discriminators; the **PDA seed
literals** embedded in it; and **custody** — every account the program owns with lamport totals. That last line is
the prize list, and it is the first thing to sort by.

Start from the authority's program set, not from the docs index. If the authority's deploy history cannot be
enumerated (RPC limits, no indexer), enumerate from the vendor's repositories and say in the report that the set is
incomplete — never present "the programs I found" as "the programs that exist".

## 2. Decide where the value is before deciding what to test

For every program: does it own accounts with lamports, or token accounts whose authority it holds? A program with
zero custody cannot pay a theft finding no matter what its authorisation looks like — and a program holding 1,400
SOL deserves a lane before a program holding rent.

Sort the map by custody, then assign.

## 3. Lanes come from the coverage plan, one surface each

`scout.py` emits a lane plan per program: instruction table and authority model; money-out paths; CPI surface;
privileged surface as confused deputy; custody accounting; composition. Each lane gets:

- the same **target briefing**: program ids, the deployed ELF hash and slot, the endpoint/semantics model, the
  refusals, and the evidence bar
- what is **already known or retracted**, so no lane re-derives a claim that was disproved
- its own findings file, and the instruction to report refutations as carefully as findings

The lead does not test in a lane. The lead keeps the map, re-verifies every claim with a control, and does the
independent replay.

## 4. Order the lanes by class yield, not by ease

The classes that have paid on live targets, in the order they should be worked:

1. **Caller-supplied CPI payloads** — an instruction that carries an instruction. Program-id allowlists are not
   message allowlists.
2. **Composition** — what happens between two calls: close then revive, version drift across v1/v2/v3, token-2022
   extensions, alternate quote mints, permissionless instructions that mutate state a privileged one trusts.
3. **Unpinned policy accounts** — a state account read without a seeds/address constraint.
4. **Payout source** — recorded accumulator versus live balance (gift into the venue, re-run the payout).
5. **Single-instruction authorisation** — last, because it is the cheapest to test and the least likely to pay; a
   matrix of 40 passing substitutions is not progress.

## 5. Map the account order before probing behaviour

The program names each failing account in its error (`AnchorError caused by account: <name>`). Shift one position
at a time and read which name the blame moves to. Two rules learned the hard way:

- A slot is resolved only when the blame moves to the **next expected field**. An unchecked field adjacent to a
  constrained one moves the blame for the wrong reason and every later field is off by one.
- A short account list fails on ownership or deserialisation before the address constraint fires. A truncated probe
  reads as "no check exists".

## 6. Static reading locates; execution decides

Two static signals lied on the same engagement: a single seed-literal reference was read as "checked in only one
place" when LLVM shares the validation helper, and a probe of an unpinned config was really a probe with too few
accounts. Use the disassembler to find where to look — the dispatch table, the seed checks, the syscalls — and then
prove behaviour on a local validator with the deployed ELF. Never file a claim that rests on the strings alone.

## 7. Close the engagement with a map, not a score

The deliverable is: every program, every value-moving instruction, its account order, and the constraint that gates
it — including the ones that held. "Cleared with a control" is the same kind of result as "exploitable", and it is
what makes the next pass cheap. A report that says only what was broken cannot be audited.
