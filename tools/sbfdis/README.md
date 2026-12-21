# sbfdis — disassemble a Solana program

A Solana program is a `.so` that contains **sBPF** bytecode, not x86. None of the mainstream disassemblers
carry an sBPF target: `objdump`, Capstone and the radare2/rizin families will parse the ELF container and
then refuse the `.text` section, which is the only part you want. This is the small tool that closes that
gap for the audit loop.

You do not need a validator or an RPC to use it. Dump the deployed program and disassemble it:

```bash
# once, from a machine with the Solana CLI
solana program dump -u https://api.mainnet-beta.solana.com <PROGRAM_ID> program.so
# then
cargo run --release -- program.so program.sbf
```

Output is one line per instruction with the program counter, and jump targets resolved:

```
000000: ldxdw r3, [r2+0x8]
000008: jne r3, 0, [0x000068]
09b410: ldxdw r3, [r2+0x0]
09b418: lddw r4, 0x70db8e22
09b428: jeq r3, r4, [0x09c378]      <- discriminator match, jumps to the handler
```

## What it is for

**1. Recovering the instruction table.** An Anchor program dispatches by comparing the first eight bytes of
instruction data against `sha256("global:<name>")[0..8]`. That comparison appears as two `lddw`/`jeq` pairs,
so a search for a known discriminator lands you in the dispatch table and the jump target names the handler
entry point. This is how you find instructions the program implements but the published IDL does not
describe — pump.fun's fee program, for example, ships `initialize_protocol_fee_recipient`,
`set_protocol_fee_withdrawal_admin` and `claim_protocol_fees` with no IDL entries.

**2. Checking whether a validation exists at all.** `sol_create_program_address` syscalls mark PDA seed
verification, `sol_log_` calls mark the error paths a program chose to explain, and a `MissingRequiredSignature`
abort marks the signer check. When a money-out handler has no seed check and no signer check between the
account parse and the transfer, that is the finding — read from the bytecode, before touching a validator.

**3. Confirming a clone is faithful.** If you prove something against a local validator, the program you
cloned should be byte-identical to mainnet. Hash both dumps.

## Caveats, stated plainly

- Branch labels are computed here (the crate's CFG node type is private), so targets are correct but
  the output does not mark which instructions are function entries.
- It disassembles; it does not decompile. Recovering types and control flow is still surgery. Expect to
  spend the effort only where an instruction moves value.
- A program can be upgraded by its authority at any time; record the ProgramData slot alongside the dump
  so a later reader knows which version you read.

## Getting the ELF without the Solana CLI

The loader keeps the code in a separate ProgramData account. Fetch the program account (36 bytes: a `u32`
tag `2` and the ProgramData pubkey), then read ProgramData in chunks — `u32` tag `3`, `u64` last-deploy
slot, `u8` has-authority flag, optional 32-byte upgrade authority, then the ELF:

```python
# getAccountInfo with dataSlice {offset, length} in 128 KiB steps, concatenate, skip the header above
```

That header is also where the **upgrade authority** lives, which matters for any finding: a bug in an
upgradeable program is a bug in whatever the authority can deploy tomorrow.
