//! 16550 UART access for the freestanding x86-64 target.
//!
//! Host tests exercise the register protocol through a mock. The real backend
//! is compiled only for x86_64-unknown-none and uses x86 port I/O
//! instructions; COM ports are not memory-mapped addresses.

use core::hint::spin_loop;

/// Primary PC UART (COM1).
pub const COM1_BASE: u16 = 0x03F8;
/// Secondary PC UART (COM2).
pub const COM2_BASE: u16 = 0x02F8;

/// Standard PC 16550 reference clock: 1.8432 MHz / (16 * 1) = 115200 baud.
pub const DEFAULT_BAUD_DIVISOR: u16 = 1;

const REG_IER: u16 = 1;
const REG_FCR: u16 = 2;
const REG_LCR: u16 = 3;
const REG_MCR: u16 = 4;
const REG_LSR: u16 = 5;
const LSR_DATA_READY: u8 = 0x01;
const LSR_THR_EMPTY: u8 = 0x20;
const TX_POLL_LIMIT: usize = 100_000;

/// Failure to make transmit progress within the fixed poll budget.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UartError {
    TransmitTimeout,
}

trait PortIo {
    fn read(&mut self, port: u16) -> u8;
    fn write(&mut self, port: u16, value: u8);
}

fn init_with<I: PortIo>(io: &mut I, base: u16) {
    io.write(base + REG_IER, 0);
    io.write(base + REG_LCR, 0x80); // DLAB=1
    io.write(base, DEFAULT_BAUD_DIVISOR as u8); // DLL
    io.write(base + REG_IER, (DEFAULT_BAUD_DIVISOR >> 8) as u8); // DLM
    io.write(base + REG_LCR, 0x03); // 8N1
    io.write(base + REG_FCR, 0xC7); // FIFO on, clear RX/TX, trigger level 14
    io.write(base + REG_IER, 0); // interrupts disabled
    io.write(base + REG_MCR, 0x0B); // DTR, RTS, OUT2
}

fn putc_with<I: PortIo>(
    io: &mut I,
    base: u16,
    byte: u8,
    poll_budget: usize,
) -> Result<(), UartError> {
    for _ in 0..poll_budget {
        if io.read(base + REG_LSR) & LSR_THR_EMPTY != 0 {
            io.write(base, byte);
            return Ok(());
        }
        spin_loop();
    }
    Err(UartError::TransmitTimeout)
}

/// Waits for one received byte. This is intentionally blocking for a REPL:
/// lack of user input is not an error condition.
fn getc_with<I: PortIo>(io: &mut I, base: u16) -> u8 {
    loop {
        if io.read(base + REG_LSR) & LSR_DATA_READY != 0 {
            return io.read(base);
        }
        spin_loop();
    }
}

fn read_line_with<I: PortIo>(
    io: &mut I,
    base: u16,
    buffer: &mut [u8],
    max: usize,
) -> Result<usize, UartError> {
    let capacity = core::cmp::min(max, buffer.len());
    let mut length = 0usize;
    // Count visible characters that were echoed but not stored because the
    // caller's buffer is full. Backspace removes these before touching stored
    // bytes, keeping the accepted prefix consistent with what the user sees.
    let mut overflow = 0usize;

    loop {
        let byte = getc_with(io, base);
        match byte {
            b'\n' | b'\r' => {
                putc_with(io, base, b'\n', TX_POLL_LIMIT)?;
                break;
            }
            0x08 | 0x7F => {
                let removed = if overflow != 0 {
                    overflow -= 1;
                    true
                } else if length != 0 {
                    length -= 1;
                    true
                } else {
                    false
                };

                if removed {
                    // Standard terminal erase sequence: BS, space, BS.
                    putc_with(io, base, 0x08, TX_POLL_LIMIT)?;
                    putc_with(io, base, b' ', TX_POLL_LIMIT)?;
                    putc_with(io, base, 0x08, TX_POLL_LIMIT)?;
                }
            }
            other => {
                if overflow == 0 && length < capacity {
                    buffer[length] = other;
                    length += 1;
                } else {
                    overflow = overflow.saturating_add(1);
                }
                // Drain and echo excess input through newline, without writing
                // beyond the caller's storage or leaking it into the next line.
                putc_with(io, base, other, TX_POLL_LIMIT)?;
            }
        }
    }

    Ok(length)
}

#[cfg(all(target_arch = "x86_64", target_os = "none"))]
struct X86PortIo;

#[cfg(all(target_arch = "x86_64", target_os = "none"))]
impl PortIo for X86PortIo {
    #[inline]
    fn read(&mut self, port: u16) -> u8 {
        let value: u8;
        // SAFETY: public target calls require ring 0 or explicit I/O permission.
        unsafe {
            core::arch::asm!(
                "in al, dx",
                in("dx") port,
                out("al") value,
                options(nomem, nostack, preserves_flags)
            );
        }
        value
    }

    #[inline]
    fn write(&mut self, port: u16, value: u8) {
        // SAFETY: public target calls require ring 0 or explicit I/O permission.
        unsafe {
            core::arch::asm!(
                "out dx, al",
                in("dx") port,
                in("al") value,
                options(nomem, nostack, preserves_flags)
            );
        }
    }
}

/// Initialize a 16550-compatible UART for 115200 baud, 8N1.
///
/// # Safety
/// Must execute in ring 0 (or with I/O permission for the port). The UART must
/// be present at the supplied x86 I/O-port base.
#[cfg(all(target_arch = "x86_64", target_os = "none"))]
pub unsafe fn init(port: u16) {
    init_with(&mut X86PortIo, port);
}

/// Transmit one byte, with a finite poll budget.
///
/// # Safety
/// Must execute in ring 0 (or with I/O permission for the port).
#[cfg(all(target_arch = "x86_64", target_os = "none"))]
pub unsafe fn putc(port: u16, byte: u8) -> Result<(), UartError> {
    putc_with(&mut X86PortIo, port, byte, TX_POLL_LIMIT)
}

/// Receive one byte, blocking until the UART reports data available.
///
/// # Safety
/// Must execute in ring 0 (or with I/O permission for the port).
#[cfg(all(target_arch = "x86_64", target_os = "none"))]
pub unsafe fn getc(port: u16) -> u8 {
    getc_with(&mut X86PortIo, port)
}

/// Read and echo a bounded line. Input beyond min(max, buffer.len()) is
/// discarded until newline, so it cannot overflow the caller's buffer.
///
/// # Safety
/// Must execute in ring 0 (or with I/O permission for the port).
#[cfg(all(target_arch = "x86_64", target_os = "none"))]
pub unsafe fn read_line(
    port: u16,
    buffer: &mut [u8],
    max: usize,
) -> Result<usize, UartError> {
    read_line_with(&mut X86PortIo, port, buffer, max)
}

#[cfg(test)]
mod tests {
    use super::*;

    struct MockPortIo<'a> {
        base: u16,
        input: &'a [u8],
        input_pos: usize,
        tx_ready: bool,
        writes: [(u16, u8); 32],
        writes_len: usize,
    }

    impl<'a> MockPortIo<'a> {
        fn new(base: u16, input: &'a [u8]) -> Self {
            Self {
                base,
                input,
                input_pos: 0,
                tx_ready: true,
                writes: [(0, 0); 32],
                writes_len: 0,
            }
        }

        fn written_bytes(&self) -> [u8; 32] {
            let mut bytes = [0; 32];
            let mut count = 0;
            for (port, value) in &self.writes[..self.writes_len] {
                if *port == self.base {
                    bytes[count] = *value;
                    count += 1;
                }
            }
            bytes
        }

        fn written_byte_count(&self) -> usize {
            self.writes[..self.writes_len]
                .iter()
                .filter(|(port, _)| *port == self.base)
                .count()
        }
    }

    impl PortIo for MockPortIo<'_> {
        fn read(&mut self, port: u16) -> u8 {
            if port == self.base + REG_LSR {
                (if self.tx_ready { LSR_THR_EMPTY } else { 0 })
                    | (if self.input_pos < self.input.len() {
                        LSR_DATA_READY
                    } else {
                        0
                    })
            } else if port == self.base {
                let byte = self.input.get(self.input_pos).copied().unwrap_or(0);
                if self.input_pos < self.input.len() {
                    self.input_pos += 1;
                }
                byte
            } else {
                0
            }
        }

        fn write(&mut self, port: u16, value: u8) {
            if self.writes_len < self.writes.len() {
                self.writes[self.writes_len] = (port, value);
                self.writes_len += 1;
            }
        }
    }

    #[test]
    fn init_programs_115200_8n1_registers() {
        let mut io = MockPortIo::new(COM1_BASE, b"");
        init_with(&mut io, COM1_BASE);

        let expected = [
            (COM1_BASE + REG_IER, 0),
            (COM1_BASE + REG_LCR, 0x80),
            (COM1_BASE, 1),
            (COM1_BASE + REG_IER, 0),
            (COM1_BASE + REG_LCR, 0x03),
            (COM1_BASE + REG_FCR, 0xC7),
            (COM1_BASE + REG_IER, 0),
            (COM1_BASE + REG_MCR, 0x0B),
        ];
        assert_eq!(&io.writes[..io.writes_len], &expected);
    }

    #[test]
    fn line_reader_handles_backspace_and_echoes() {
        let mut io = MockPortIo::new(COM1_BASE, b"HEL\x08LO\r");
        let mut buffer = [0u8; 8];

        let length = read_line_with(&mut io, COM1_BASE, &mut buffer, 8).unwrap();

        assert_eq!(length, 4);
        assert_eq!(&buffer[..length], b"HELO");
        assert_eq!(
            &io.written_bytes()[..io.written_byte_count()],
            b"HEL\x08 \x08LO\n"
        );
    }

    #[test]
    fn line_reader_clamps_capacity_and_drains_overflow() {
        let mut io = MockPortIo::new(COM1_BASE, b"abcdef\r");
        let mut buffer = [0u8; 2];

        let length = read_line_with(&mut io, COM1_BASE, &mut buffer, usize::MAX).unwrap();

        assert_eq!(length, 2);
        assert_eq!(&buffer, b"ab");
        assert_eq!(
            &io.written_bytes()[..io.written_byte_count()],
            b"abcdef\n"
        );
        assert_eq!(io.input_pos, io.input.len());
    }

    #[test]
    fn backspace_removes_echoed_overflow_before_stored_bytes() {
        let mut io = MockPortIo::new(COM1_BASE, b"abc\x08\r");
        let mut buffer = [0u8; 2];

        let length = read_line_with(&mut io, COM1_BASE, &mut buffer, 2).unwrap();

        assert_eq!(length, 2);
        assert_eq!(&buffer, b"ab");
        assert_eq!(
            &io.written_bytes()[..io.written_byte_count()],
            b"abc\x08 \x08\n"
        );
        assert_eq!(io.input_pos, io.input.len());
    }

    #[test]
    fn backspace_can_then_remove_stored_text_after_overflow() {
        let mut io = MockPortIo::new(COM1_BASE, b"abcd\x08\x08\x08Z\r");
        let mut buffer = [0u8; 2];

        let length = read_line_with(&mut io, COM1_BASE, &mut buffer, 2).unwrap();

        assert_eq!(length, 2);
        assert_eq!(&buffer, b"aZ");
        assert_eq!(io.input_pos, io.input.len());
    }

    #[test]
    fn zero_capacity_still_drains_the_line() {
        let mut io = MockPortIo::new(COM1_BASE, b"abc\r");
        let mut buffer = [];

        let length = read_line_with(&mut io, COM1_BASE, &mut buffer, 0).unwrap();

        assert_eq!(length, 0);
        assert_eq!(io.input_pos, io.input.len());
        assert_eq!(
            &io.written_bytes()[..io.written_byte_count()],
            b"abc\n"
        );
    }

    #[test]
    fn transmit_poll_fails_closed_after_its_budget() {
        let mut io = MockPortIo::new(COM1_BASE, b"");
        io.tx_ready = false;

        assert_eq!(
            putc_with(&mut io, COM1_BASE, b'X', 3),
            Err(UartError::TransmitTimeout)
        );
        assert_eq!(io.writes_len, 0);
    }
}
