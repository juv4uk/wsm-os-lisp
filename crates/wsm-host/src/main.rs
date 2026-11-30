//! std host: replay pinned SENS result records against the WASI Rust core.
//!
//! The Wasmtime embedder supplies only the four Preview 1 imports the core
//! declares, and rejects any other import before instantiation. It is a
//! harness, not a semantic authority: every expected byte comes from the
//! pinned witness file.

use anyhow::{anyhow, bail, Context, Result};
use std::env;
use std::fs;
use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use wasmtime::error::Error as WasmError;
use wasmtime::{Caller, Engine, Linker, Memory, Module, Store, TypedFunc};

const IMPORT_MODULE: &str = "wasi_snapshot_preview1";
const IMPORT_ALLOWLIST: &[&str] = &["args_sizes_get", "args_get", "fd_write", "proc_exit"];

struct HostState {
    argv: Vec<Vec<u8>>,
    stdout: Vec<u8>,
    stderr: Vec<u8>,
    exit_code: u32,
    exit_called: bool,
}

type WasmResult<T> = wasmtime::Result<T>;

fn exported_memory(caller: &mut Caller<'_, HostState>) -> WasmResult<Memory> {
    caller
        .get_export("memory")
        .and_then(|export| export.into_memory())
        .ok_or_else(|| WasmError::msg("wasm module has no exported memory"))
}

fn create_linker(engine: &Engine) -> Result<Linker<HostState>> {
    let mut linker = Linker::new(engine);

    linker.func_wrap(
        IMPORT_MODULE,
        "args_sizes_get",
        |mut caller: Caller<'_, HostState>, argc_ptr: u32, size_ptr: u32| -> WasmResult<u32> {
            let argc = caller.data().argv.len() as u32;
            let size: u32 = caller.data().argv.iter().map(|arg| arg.len() as u32).sum();
            let memory = exported_memory(&mut caller)?;
            memory
                .write(&mut caller, argc_ptr as usize, &argc.to_le_bytes())
                .map_err(|e| WasmError::msg(e.to_string()))?;
            memory
                .write(&mut caller, size_ptr as usize, &size.to_le_bytes())
                .map_err(|e| WasmError::msg(e.to_string()))?;
            Ok(0)
        },
    )
    .map_err(|error| anyhow!("registering WASI import: {error}"))?;

    linker.func_wrap(
        IMPORT_MODULE,
        "args_get",
        |mut caller: Caller<'_, HostState>, argv_ptr: u32, buf_ptr: u32| -> WasmResult<u32> {
            let args = caller.data().argv.clone();
            let memory = exported_memory(&mut caller)?;
            let mut cursor = buf_ptr as usize;
            let mut offsets = Vec::with_capacity(args.len());
            for arg in &args {
                offsets.push(cursor as u32);
                cursor += arg.len();
            }
            for (index, offset) in offsets.iter().enumerate() {
                memory
                    .write(&mut caller, argv_ptr as usize + index * 4, &offset.to_le_bytes())
                    .map_err(|e| WasmError::msg(e.to_string()))?;
            }
            for (arg, offset) in args.iter().zip(offsets.iter()) {
                memory
                    .write(&mut caller, *offset as usize, arg)
                    .map_err(|e| WasmError::msg(e.to_string()))?;
            }
            Ok(0)
        },
    )
    .map_err(|error| anyhow!("registering WASI import: {error}"))?;

    linker.func_wrap(
        IMPORT_MODULE,
        "fd_write",
        |mut caller: Caller<'_, HostState>,
         fd: u32,
         iovs: u32,
         iovs_len: u32,
         nwritten_ptr: u32|
         -> WasmResult<u32> {
            let memory = exported_memory(&mut caller)?;
            let mut collected = Vec::new();
            for index in 0..iovs_len {
                let mut header = [0u8; 8];
                memory
                    .read(&mut caller, iovs as usize + index as usize * 8, &mut header)
                    .map_err(|e| WasmError::msg(e.to_string()))?;
                let pointer = u32::from_le_bytes([header[0], header[1], header[2], header[3]]);
                let length = u32::from_le_bytes([header[4], header[5], header[6], header[7]]);
                let mut bytes = vec![0u8; length as usize];
                memory
                    .read(&mut caller, pointer as usize, &mut bytes)
                    .map_err(|e| WasmError::msg(e.to_string()))?;
                collected.extend_from_slice(&bytes);
            }
            match fd {
                1 => caller.data_mut().stdout.extend_from_slice(&collected),
                2 => caller.data_mut().stderr.extend_from_slice(&collected),
                _ => return Ok(8), // BADF: no other descriptor is admitted
            }
            memory
                .write(
                    &mut caller,
                    nwritten_ptr as usize,
                    &(collected.len() as u32).to_le_bytes(),
                )
                .map_err(|e| WasmError::msg(e.to_string()))?;
            Ok(0)
        },
    )
    .map_err(|error| anyhow!("registering WASI import: {error}"))?;

    linker.func_wrap(
        IMPORT_MODULE,
        "proc_exit",
        |mut caller: Caller<'_, HostState>, code: u32| -> WasmResult<()> {
            let state = caller.data_mut();
            state.exit_code = code;
            state.exit_called = true;
            Err(WasmError::msg(format!("proc_exit {code}")))
        },
    )
    .map_err(|error| anyhow!("registering WASI import: {error}"))?;

    Ok(linker)
}

fn check_import_allowlist(module: &Module) -> Result<Vec<String>> {
    let mut seen = Vec::new();
    for import in module.imports() {
        if import.module() != IMPORT_MODULE || !IMPORT_ALLOWLIST.contains(&import.name()) {
            bail!(
                "forbidden WASI import {}.{}",
                import.module(),
                import.name()
            );
        }
        if !seen.iter().any(|name| name == import.name()) {
            seen.push(import.name().to_string());
        }
    }
    Ok(seen)
}

fn run(wasm: &Module, source: &str) -> Result<(Vec<u8>, Vec<u8>, u32)> {
    let engine = wasm.engine();
    let mut store = Store::new(
        engine,
        HostState {
            argv: vec![b"wsm-core.wasm".to_vec(), source.as_bytes().to_vec()],
            stdout: Vec::new(),
            stderr: Vec::new(),
            exit_code: 0,
            exit_called: false,
        },
    );
    let linker = create_linker(engine)?;
    let instance = linker
        .instantiate(&mut store, wasm)
        .map_err(|error| anyhow!("instantiating WASI core: {error}"))?;
    let start: TypedFunc<(), ()> = instance
        .get_typed_func(&mut store, "_start")
        .map_err(|error| anyhow!("missing _start export: {error}"))?;
    let call_result = start.call(&mut store, ());
    let state = store.data();
    let exit_code = if state.exit_called {
        state.exit_code
    } else if call_result.is_err() {
        1
    } else {
        0
    };
    Ok((state.stdout.clone(), state.stderr.clone(), exit_code))
}

/// Interactive host REPL: each stdin line is one fresh call of the same WASI
/// core. The host does not add semantics, state or a prompt; it forwards the
/// core's stdout to stdout and its rejection diagnostic to stderr, then keeps
/// reading. A rejected line therefore never terminates the session.
fn run_repl(wasm: &Module) -> Result<()> {
    let stdin = io::stdin();
    let mut stdout = io::stdout().lock();
    let mut stderr = io::stderr().lock();
    for line in stdin.lock().lines() {
        let line = line.context("reading REPL input")?;
        let source = line.trim_end_matches(['\r', '\n']);
        let (core_stdout, core_stderr, exit_code) = run(wasm, source)?;
        stdout
            .write_all(&core_stdout)
            .context("writing REPL stdout")?;
        stdout.flush().context("flushing REPL stdout")?;
        if exit_code != 0 {
            stderr
                .write_all(&core_stderr)
                .context("writing REPL stderr")?;
            stderr.flush().context("flushing REPL stderr")?;
        }
    }
    Ok(())
}

fn option_value(args: &[String], name: &str) -> Result<String> {
    args.iter()
        .position(|arg| arg == name)
        .and_then(|index| args.get(index + 1))
        .cloned()
        .ok_or_else(|| anyhow!("missing required option {name}"))
}

fn is_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

fn main() -> Result<()> {
    let args: Vec<String> = env::args().collect();
    let repl_mode = args.iter().any(|arg| arg == "--repl");
    let wasm_path = PathBuf::from(option_value(&args, "--wasm")?);

    let engine = Engine::default();
    let module = Module::from_file(&engine, &wasm_path)
        .map_err(|error| anyhow!("loading WASI core module: {error}"))?;
    let imports = check_import_allowlist(&module)?;

    if repl_mode {
        return run_repl(&module);
    }

    let witness_path = PathBuf::from(option_value(&args, "--witness")?);
    let module_sha256 = option_value(&args, "--module-sha256")?;
    if !is_sha256(&module_sha256) {
        bail!("--module-sha256 must be 64 lowercase/uppercase hex digits");
    }
    let oracle_sha256 = option_value(&args, "--oracle-sha256")?;
    if !is_sha256(&oracle_sha256) {
        bail!("--oracle-sha256 must be 64 lowercase/uppercase hex digits");
    }
    let out = option_value(&args, "--out").map(PathBuf::from).ok();

    let raw = fs::read_to_string(&witness_path).context("reading pinned witness")?;
    let document: serde_json::Value = serde_json::from_str(&raw).context("parsing pinned witness")?;
    let records = document
        .get("records")
        .and_then(|value| value.as_array())
        .ok_or_else(|| anyhow!("witness has no records array"))?;

    let mut cases = Vec::new();
    for record in records {
        let source = record
            .get("source_projection")
            .and_then(|value| value.as_str())
            .ok_or_else(|| anyhow!("record has no source_projection"))?;
        let expected_stdout = record
            .get("sens_stdout")
            .and_then(|value| value.as_str())
            .ok_or_else(|| anyhow!("record has no sens_stdout"))?;
        let expected_stderr = record
            .get("sens_stderr")
            .and_then(|value| value.as_str())
            .ok_or_else(|| anyhow!("record has no sens_stderr"))?;
        let expected_exit = record
            .get("sens_exit")
            .and_then(|value| value.as_u64())
            .ok_or_else(|| anyhow!("record has no sens_exit"))?;

        let (stdout, stderr, exit_code) = run(&module, source)?;
        let actual_stdout = String::from_utf8_lossy(&stdout);
        let actual_stderr = String::from_utf8_lossy(&stderr);
        let matched = stdout == expected_stdout.as_bytes()
            && stderr == expected_stderr.as_bytes()
            && exit_code as u64 == expected_exit;
        cases.push(serde_json::json!({
            "source_projection": source,
            "expected_stdout": expected_stdout,
            "actual_stdout": actual_stdout,
            "expected_stderr": expected_stderr,
            "actual_stderr": actual_stderr,
            "expected_exit": expected_exit,
            "actual_exit": exit_code,
            "matched": matched,
        }));
        println!(
            "CASE {} {} -> exit {} stdout {:?} stderr_bytes={} matched={}",
            cases.len(),
            source,
            exit_code,
            actual_stdout,
            stderr.len(),
            matched
        );
        if !matched {
            bail!("byte-exact result record mismatch for {source}");
        }
    }

    // Extra fail-closed witness: an unadmitted source must emit no stdout and
    // return a nonzero exit. This source is not part of the pinned oracle.
    let (negative_stdout, negative_stderr, negative_exit) = run(&module, "(+ 1 2)")?;
    let negative_ok = negative_stdout.is_empty()
        && negative_exit != 0
        && String::from_utf8_lossy(&negative_stderr).contains("WSM-CORE-FAIL-CLOSED");
    println!(
        "CASE negative (+ 1 2) -> exit {} stdout {:?} fail_closed={}",
        negative_exit,
        String::from_utf8_lossy(&negative_stdout),
        negative_ok
    );
    if !negative_ok {
        bail!("unadmitted source did not fail closed");
    }

    let witness_out = serde_json::json!({
        "schema": "wsm-rust-wasi-lisp-witness/1",
        "status": "PASS",
        "language_contract": "12.0",
        "core": "wsm-core (no_std, no_alloc)",
        "host": "wsm-host / wasmtime 51.0.0",
        "module_sha256": module_sha256.to_ascii_lowercase(),
        "import_allowlist": imports,
        "oracle": {
            "path": witness_path.to_string_lossy(),
            "sha256": oracle_sha256.to_ascii_lowercase(),
            "schema": document.get("schema").cloned().unwrap_or_default(),
            "sens_pin": document.get("sens_pin").cloned().unwrap_or_default(),
        },
        "comparison": "byte-exact stdout, stderr and exit for every pinned record",
        "cases": cases,
        "negative_unadmitted": {
            "source": "(+ 1 2)",
            "stdout": String::from_utf8_lossy(&negative_stdout),
            "stderr": String::from_utf8_lossy(&negative_stderr),
            "exit": negative_exit,
            "fail_closed": true,
        },
    });

    if let Some(path) = out {
        fs::write(&path, serde_json::to_string_pretty(&witness_out)? + "\n")
            .context("writing witness output")?;
        println!("WITNESS_WRITTEN {}", path.display());
    }

    println!(
        "RUST-LISP-MACHINE-WITNESS-PASS: {} records + negative, sha256={}",
        cases.len(),
        module_sha256.to_ascii_lowercase()
    );
    Ok(())
}
