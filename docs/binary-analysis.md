# Binary analysis: which tool answers which question

A reference for the moment an audit stops reading source and starts reading bytes. The list is split by
what the target *is*, because the most common wasted hour in a binary is pointing the wrong toolchain at a
file format it cannot decode.

## Solana programs (sBPF)

A deployed program is an ELF whose `.text` is sBPF bytecode. `solana program dump <id> out.so` writes it;
the loader keeps the code in a separate ProgramData account if you would rather fetch it over JSON-RPC.

| Question | Tool |
| --- | --- |
| Disassemble the instructions, recover the dispatch table, see whether a signer/PDA check exists | [`tools/sbfdis`](sbfdis/README.md) — ours, because nothing mainstream has an sBPF backend |
| Instruction names and account lists the vendor documents | the program's Anchor IDL (the deployed program may implement more than its IDL lists) |
| Which instructions exist in the binary but not in the IDL | `strings` for `Instruction: <Name>` labels, then `sha256("global:<snake_name>")[0..8]` for each candidate discriminator |
| Which instructions have ever fired | `getSignaturesForAddress` on the program, then decode each transaction's *inner* instructions — CPIs are where a program's instructions usually run |
| The seed strings for PDAs | `strings` and look for hyphenated literals (`protocol-fee-recipient`, `referral-vault`); programs embed them verbatim |
| Account layout of a state struct | the IDL's `accounts` types; decode on-chain data in that field order, checking the total length matches |
| Whether a clone is faithful | compare `sha256sum` of the dumped ELF with the ProgramData bytes |

Reading a clone's ELF header also gives the **upgrade authority** and the last-deploy slot. Any finding in
an upgradeable program is a finding about the code as of that slot, and about everything the authority can
deploy afterwards.

## Native binaries (x86/ARM)

| Question | Tool |
| --- | --- |
| What does this executable do, in capability terms | **capa** (FLARE) — maps behaviour to ATT&CK/MBC, works on ELF and PE |
| Obfuscated strings the normal `strings` cannot see | **FLOSS** (FLARE) |
| Full decompilation to C-like output | **RetDec**, **zword** (whole-binary, built for agents) |
| Interactive disassembly and patching | **radare2** / **Rizin** (with **Cutter** as the GUI) |
| Symbolic execution and path exploration | **angr**; **Miasm** and **Triton** for hand-rolled analysis |
| Parsing and rewriting the container (ELF, PE, Mach-O) | **LIEF** |
| Fast disassembly of raw bytes in a script | **Capstone** |
| Debugging with heap/exploit awareness | **pwndbg** or **GEF** on GDB/LLDB; **x64dbg** on Windows |
| Identifying a packed file before anything else | **Detect It Easy**, then **UPX -d** for the common case |
| Signatures for a family of samples | **YARA** |
| PE internals and anomalies | **PE-bear** |
| Hex editing with structure templates | **ImHex** |

Order that wastes nothing: `Detect It Easy` → `capa` → `FLOSS` → `radare2`/`zword` on the functions capa
flagged. Do not decompile a 40 MB binary first and read it second.

## Mobile and managed runtimes

| Target | Tool |
| --- | --- |
| Android APK/DEX back to Java | **jadx** |
| Rebuild an APK after patching resources or smali | **Apktool**; **dex2jar** when the DEX needs to reach a JVM tool |
| .NET assemblies | **ILSpy** (cross-platform) or **dnSpy** (Windows, editable) |
| Hooking a running app instead of reading it | **Frida** — often the only way to see a value that is computed after decryption |

## Memory

**Volatility 3** for RAM images: process lists, injected regions, cached credentials. Pair it with YARA
rules for the target's family. Reach for it when the artefact is a memory dump rather than a file.

## Two static readings that lie, and what to do instead

Both cost real time on a live program, so they belong here rather than in a war story.

**One seed literal is not one call site.** A grep for `protocol-fee-recipient` or `global-params` in the binary
finds a single occurrence and the tempting conclusion is "this account is validated in only one place". LLVM
shares the address-validation helper across handlers, so the literal is a shared constant, not a per-instruction
check. Measured disproof: an instruction that appeared to pass its config account unpinned refused a fabricated
account with `ConstraintSeeds`, printing both the supplied address and the derived one. Read the call graph from
the handler entry, not the string frequency.

**A short account list returns a different error than an unpinned account.** Anchor evaluates account
deserialisation and ownership before the address constraint, so a probe that passes too few accounts fails with
`AccountOwnedByWrongProgram` or `AccountOwnedByWrongProgram`-adjacent errors and looks like "no check exists".
Always probe with the full, correctly ordered account list before concluding that a constraint is missing, and
treat a refusal that names the *next* field as evidence the list is short rather than the check absent.

The general rule: static reading tells you where to aim. Only execution tells you what is true, and only a
control that succeeds proves the refusal measured the constraint you think it did.

## What this does not solve

Tools decode; they do not decide. A decompiled function is not a finding until something shows the
behaviour it enables — which is why the loop is bytecode first, then a local clone, then the evidence gate
in `tools/report_check.py`.
