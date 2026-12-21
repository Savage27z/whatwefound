use std::collections::BTreeMap;
use std::fs::File;
use std::io::{BufWriter, Write};
use std::sync::Arc;
use solana_sbpf::disassembler::disassemble_instruction;
use solana_sbpf::ebpf;
use solana_sbpf::elf::Executable;
use solana_sbpf::memory_region::{AccessType, MemoryMapping, MemoryRegion};
use solana_sbpf::program::{BuiltinProgram, FunctionRegistry};
use solana_sbpf::verifier::RequisiteVerifier;
use solana_sbpf::vm::{Config, ContextObject};

struct Ctx {
    mapping: MemoryMapping,
}

impl ContextObject for Ctx {
    fn consume(&mut self, _amount: u64) {}
    fn get_remaining(&self) -> u64 {
        u64::MAX
    }
    fn active_mapping(&mut self) -> &mut MemoryMapping {
        &mut self.mapping
    }
    fn handle_access_violation(
        &mut self,
        _region: &mut MemoryRegion,
        _region_max_len: u64,
        _access_type: AccessType,
        _vm_addr: u64,
        _len: u64,
    ) {
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let (path, out) = (&args[1], &args[2]);
    let bytes = std::fs::read(path).expect("read elf");
    let config = Config::default();
    let loader: Arc<BuiltinProgram<Ctx>> = Arc::new(BuiltinProgram::new_loader(config.clone()));
    let exe = Executable::<Ctx>::from_elf(&bytes, loader.clone()).expect("load elf");
    let version = exe.get_sbpf_version();
    let mapping = MemoryMapping::new(1, &config, version);
    let ctx = Ctx { mapping };
    let _ = &ctx;
    let (vaddr, text) = exe.get_text_bytes();
    let cfg = BTreeMap::new();
    let count = text.len() / 8;
    let reg = FunctionRegistry::default();
    let mut w = BufWriter::new(File::create(out).expect("create out"));
    writeln!(w, "; text vaddr {:#x} len {} version {:?}", vaddr, text.len(), version).unwrap();
    for (i, chunk) in text.chunks(8).enumerate() {
        if chunk.len() < 8 {
            break;
        }
        let insn = ebpf::Insn {
            ptr: i * 8,
            opc: chunk[0],
            dst: chunk[1] & 0x0f,
            src: chunk[1] >> 4,
            off: i16::from_le_bytes([chunk[2], chunk[3]]),
            imm: i64::from(i32::from_le_bytes([chunk[4], chunk[5], chunk[6], chunk[7]])),
        };
        let mut line = disassemble_instruction(&insn, i, &cfg, &reg, &loader, version);
        if let Some(rest) = line.strip_suffix("[invalid]") {
            // CfgNode is private in this crate version, so resolve jump targets here.
            let target = (i as i64 + 1 + insn.off as i64) as usize;
            line = format!("{}[0x{:06x}]", rest, (target * 8) as u64);
        }
        writeln!(w, "{:06x}: {}", i * 8, line).unwrap();
    }
    w.flush().unwrap();
    println!("wrote {} ({} instructions)", out, text.len() / 8);
}
