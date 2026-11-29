//! WASI command entry for the Rust Lisp-machine core witness.
//!
//! Minimal Preview 1 surface only: args_sizes_get, args_get, fd_write,
//! proc_exit (via the `__wasi_proc_exit` bridge used by wasi-libc startup).
//! No filesystem, clock, randomness or network import is declared.
//! `crt1-command.o` owns `_start`; this module provides `__main_void` and the
//! small symbols its startup needs.

#![no_std]
#![no_main]

use core::ffi::c_void;
use core::panic::PanicInfo;
use wsm_core::{evaluate_to_bytes, write_error_stderr, OUTPUT_CAPACITY, STDERR_CAPACITY};

#[repr(C)]
struct Iovec {
    buf: *const u8,
    buf_len: u32,
}

#[link(wasm_import_module = "wasi_snapshot_preview1")]
extern "C" {
    fn args_sizes_get(argc: *mut u32, argv_buf_size: *mut u32) -> u32;
    fn args_get(argv: *mut *const u8, argv_buf: *mut u8) -> u32;
    fn fd_write(fd: u32, iovs: *const Iovec, iovs_len: u32, nwritten: *mut u32) -> u32;
    fn proc_exit(code: u32) -> !;
}

#[panic_handler]
fn panic(_: &PanicInfo) -> ! {
    unsafe { proc_exit(1) }
}

/// wasi-libc startup calls this hook and uses the returned value as exit code.
#[no_mangle]
pub extern "C" fn __main_void() -> i32 {
    unsafe { entry() as i32 }
}

/// wasi-libc startup references this destructor hook.
#[no_mangle]
pub extern "C" fn __wasm_call_dtors() {}

/// Bridge the WASI import to the symbol name wasi-libc startup expects.
#[no_mangle]
pub unsafe extern "C" fn __wasi_proc_exit(code: u32) -> ! {
    proc_exit(code)
}

/// compiler_builtins does not supply `memcmp` for this no_std target.
#[no_mangle]
pub unsafe extern "C" fn memcmp(a: *const c_void, b: *const c_void, count: usize) -> i32 {
    let left = a.cast::<u8>();
    let right = b.cast::<u8>();
    for index in 0..count {
        let difference = *left.add(index) as i32 - *right.add(index) as i32;
        if difference != 0 {
            return difference;
        }
    }
    0
}

unsafe fn write_fd(fd: u32, bytes: &[u8]) -> bool {
    let iov = Iovec {
        buf: bytes.as_ptr(),
        buf_len: bytes.len() as u32,
    };
    let mut written = 0u32;
    fd_write(fd, &iov, 1, &mut written) == 0 && written == bytes.len() as u32
}

unsafe fn entry() -> u32 {
    let mut argc = 0u32;
    let mut buffer_size = 0u32;
    if args_sizes_get(&mut argc, &mut buffer_size) != 0 || argc < 2 {
        return 1;
    }

    let mut argv = [0u32; 4];
    let mut argv_buf = [0u8; 512];
    if args_get(argv.as_mut_ptr() as *mut *const u8, argv_buf.as_mut_ptr()) != 0 {
        return 1;
    }

    let base = argv_buf.as_ptr() as usize;
    let start = argv[1] as usize;
    if start < base || start >= base.saturating_add(argv_buf.len()) {
        return 1;
    }
    let relative = start - base;
    let mut end = relative;
    while end < argv_buf.len() && argv_buf[end] != 0 {
        end += 1;
    }
    if end >= argv_buf.len() {
        return 1;
    }
    let source = &argv_buf[relative..end];

    let mut output = [0u8; OUTPUT_CAPACITY + 1];
    match evaluate_to_bytes(source, &mut output) {
        Ok(length) => {
            output[length] = b'\n';
            if !write_fd(1, &output[..length + 1]) {
                return 1;
            }
            0
        }
        Err(error) => {
            let mut diagnostic = [0u8; STDERR_CAPACITY];
            let length = write_error_stderr(&error, &mut diagnostic).unwrap_or(0);
            if !write_fd(2, &diagnostic[..length]) {
                return 1;
            }
            error.exit_code()
        }
    }
}
