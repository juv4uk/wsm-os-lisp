use std::env;
use std::fs;
use std::path::PathBuf;

use cml::ir::{Ir, PrimOp};
use cml::sens_current_lowering::lower_current_sens_binary_projection;
use cml::compiler_mechanism::RichCompilerMechanismRef;
use cml::x86_freestanding::X86FreestandingBackend;

const SOURCE: &str = "10 100 00 10 111 00 10 111 00 000 00 000 01 00 000 01 01";

fn count_pair_construct(ir: &Ir) -> usize {
    match ir {
        Ir::Prim { op, args } => {
            usize::from(matches!(
                op,
                PrimOp::CompilerMechanism(RichCompilerMechanismRef::PairConstruct)
            )) + args.iter().map(count_pair_construct).sum::<usize>()
        }
        Ir::App { func, args } => {
            count_pair_construct(func) + args.iter().map(count_pair_construct).sum::<usize>()
        }
        Ir::Lambda { body, .. } | Ir::Def { value: body, .. } => count_pair_construct(body),
        Ir::Cond { branches } => branches
            .iter()
            .map(|(test, body)| count_pair_construct(test) + count_pair_construct(body))
            .sum(),
        Ir::CondMatch { branches } => branches
            .iter()
            .map(|(test, _, body)| count_pair_construct(test) + count_pair_construct(body))
            .sum(),
        Ir::Let { bindings, body } => {
            bindings
                .iter()
                .map(|(_, value)| count_pair_construct(value))
                .sum::<usize>()
                + count_pair_construct(body)
        }
        _ => 0,
    }
}

fn assert_no_legacy(ir: &Ir) {
    match ir {
        Ir::Sid(_) | Ir::Builtin(_) => {
            panic!("SENS canonical lowering leaked legacy callable identity: {ir:?}")
        }
        Ir::Prim { args, .. } => args.iter().for_each(assert_no_legacy),
        Ir::App { func, args } => {
            assert_no_legacy(func);
            args.iter().for_each(assert_no_legacy);
        }
        Ir::Lambda { body, .. } | Ir::Def { value: body, .. } => assert_no_legacy(body),
        Ir::Cond { branches } => {
            for (test, body) in branches {
                assert_no_legacy(test);
                assert_no_legacy(body);
            }
        }
        Ir::CondMatch { branches } => {
            for (test, _, body) in branches {
                assert_no_legacy(test);
                assert_no_legacy(body);
            }
        }
        Ir::Let { bindings, body } => {
            for (_, value) in bindings {
                assert_no_legacy(value);
            }
            assert_no_legacy(body);
        }
        _ => {}
    }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    assert_eq!(args.len(), 2, "usage: cml-gc-root-producer <output-dir>");
    let output = PathBuf::from(&args[1]);
    fs::create_dir_all(&output).expect("create output directory");

    let export_path = env::var_os("SENS_COMPILER_EXPORT_FILE")
        .map(PathBuf::from)
        .expect("SENS_COMPILER_EXPORT_FILE must point to the pinned SENS compiler export");
    let compiler_export = fs::read_to_string(&export_path)
        .expect("read the pinned SENS compiler export");
    let lowered = lower_current_sens_binary_projection(SOURCE, &compiler_export)
        .expect("canonical SENS PairConstruct source must pass verified registry admission");

    assert_eq!(
        lowered.authority,
        cml::sens_domain_bridge::pinned_authority().expect("pinned SENS authority")
    );
    assert_eq!(lowered.ir.len(), 1, "fixture must lower to one program expression");
    for expression in &lowered.ir {
        assert_no_legacy(expression);
    }

    let pair_count = count_pair_construct(&lowered.ir[0]);
    assert_eq!(pair_count, 2, "canonical source must admit exactly two PairConstruct calls");

    let compiled = X86FreestandingBackend::new()
        .compile_program_with_metadata(&lowered.ir)
        .expect("compile SENS-authorized PairConstruct program");
    assert!(compiled.validate_gc_root_maps(), "CML root-map projection must validate");
    assert_eq!(compiled.gc_root_maps.len(), pair_count);
    for (expected_id, record) in compiled.gc_root_maps.iter().enumerate() {
        assert_eq!(record.id, expected_id, "site IDs must be dense and deterministic");
        assert_eq!(record.allocator, "wsm_cons");
        assert_eq!(record.certificate_kind, "runtime-call-structured");
        assert_eq!(record.register_roots, vec!["%rdx", "%rsi"]);
        assert!(record.stack_offsets.len() <= 2, "GCRM v1 admits at most two stack roots");
        assert_eq!(record.frame_bytes % 16, 0);
        assert!(record.stack_offsets.iter().all(|offset| {
            offset % 8 == 0 && offset + 8 <= record.frame_bytes
        }));
        let call_and_label = format!("    call wsm_cons\n{}:", record.return_label);
        assert!(
            compiled.assembly.contains(&call_and_label),
            "root return PC must be immediately after its allocator CALL"
        );
    }

    let manifest = compiled.gc_root_map_manifest();
    let bound_assembly = compiled
        .assembly_with_gc_root_pc_bindings()
        .expect("compiler-owned root metadata must bind through linker relocations");

    fs::write(output.join("source.sens-binary.txt"), SOURCE)
        .expect("write canonical SENS source projection");
    fs::write(output.join("CML_GC_ROOT_MAP_V1.txt"), manifest)
        .expect("write CML root manifest");
    fs::write(output.join("cml-generated.s"), bound_assembly)
        .expect("write CML-generated assembly");
    println!(
        "CML-GC-ROOT-PRODUCER-PASS: {pair_count} SENS-authorized PairConstruct sites from verified compiler export"
    );
}
