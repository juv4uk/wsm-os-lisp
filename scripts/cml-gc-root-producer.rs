use std::env;
use std::fs;
use std::path::PathBuf;

use cml::lower;
use cml::parser;
use cml::x86_freestanding::X86FreestandingBackend;

fn main() {
    let args: Vec<String> = env::args().collect();
    assert_eq!(args.len(), 2, "usage: cml-gc-root-producer <output-dir>");
    let output = PathBuf::from(&args[1]);
    fs::create_dir_all(&output).expect("create output directory");

    // The bounded fixture intentionally exercises three CML-certified
    // quote-bounded wsm_cons sites. It does not enable collection.
    let source = "(quote (A B C))";
    let expressions = parser::parse(source).expect("parse pinned SENS/CML fixture");
    let program = lower::lower_program(&expressions).expect("lower pinned SENS/CML fixture");
    let compiled = X86FreestandingBackend::new()
        .compile_program_with_metadata(&program)
        .expect("compile pinned CML fixture");

    assert!(compiled.validate_gc_root_maps(), "CML root-map projection must validate");
    let quote_records: Vec<_> = compiled
        .gc_root_maps
        .iter()
        .filter(|record| record.certificate_kind == "quote-bounded")
        .collect();
    assert_eq!(quote_records.len(), 3, "expected three quote allocation safepoints");
    assert_eq!(compiled.gc_root_maps.len(), 3, "fixture must contain no other allocator family");

    for (expected_id, record) in quote_records.iter().enumerate() {
        assert_eq!(record.id, expected_id, "site IDs must be dense and deterministic");
        assert_eq!(record.allocator, "wsm_cons");
        assert_eq!(record.stack_offsets.len(), 1, "WSM wire v1 admits at most two stack roots");
        assert_eq!(record.register_roots, vec!["%rdx", "%rsi"]);
        assert_eq!(record.frame_bytes % 16, 0);
        assert!(record.stack_offsets[0] + 8 <= record.frame_bytes);
    }

    let manifest = compiled.gc_root_map_manifest();
    let bound_assembly = compiled
        .assembly_with_gc_root_pc_bindings()
        .expect("compiler-owned root metadata must bind through linker relocations");

    fs::write(output.join("source.lisp"), source).expect("write source projection");
    fs::write(output.join("CML_GC_ROOT_MAP_V1.txt"), manifest).expect("write CML root manifest");
    fs::write(output.join("cml-generated.s"), bound_assembly).expect("write CML-generated assembly");
    println!("CML-GC-ROOT-PRODUCER-PASS: 3 quote-bounded sites from compiler API");
}
