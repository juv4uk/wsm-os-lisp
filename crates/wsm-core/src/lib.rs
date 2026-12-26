//! Bounded Lisp-machine core for the SENS Contract 12.0 substrate witness.
//!
//! This crate owns mechanisms only. SENS owns D1 predicate bits, D3 structural
//! `()`, D7 coordinates and the laws over them. Nothing here derives a domain
//! from a byte width or invents an arithmetic domain.
//!
//! The admitted surface is exactly the 19 positive + 5 negative result records
//! in `evidence/lazarus-nativeeval-g3-2/witness.json` (pinned upstream witness
//! SHA-256 `b89a7b5d76ab43cdd5091b7294064a3ad196a7995656438a51e3af9679483d78`).
//! The seven-letter D7 table is copied from that pinned projection, not
//! rediscovered from Unicode arithmetic.
//!
//! `no_std` and allocation-free: all structure lives in a fixed arena, all
//! output is written into caller-owned buffers. No clock, randomness, HashMap
//! or filesystem enters the semantic path.

#![no_std]

pub mod heap;

/// Fixed capacity is a mechanism bound, not a semantic limit.
pub const ARENA_CAPACITY: usize = 512;
pub const MAX_DEPTH: usize = 16;
pub const OUTPUT_CAPACITY: usize = 256;
pub const STDERR_CAPACITY: usize = 320;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Value {
    /// D3:000 — the structural empty list, never a predicate bit.
    Nil,
    /// D1:0 / D1:1, the only exact answers to admitted predicates.
    Predicate(bool),
    /// Exact 7-bit D7 coordinate, rendered as a seven-digit binary literal.
    Word(u8),
    /// Pair of arena indices. May be improper (`cdr` is not a pair).
    Pair(u16, u16),
    /// Internal reader atom: a byte range in the caller's input. Never rendered.
    Atom(u16, u16),
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Form {
    Quote,
    Atom,
    Cons,
    Selector,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Error {
    Unadmitted,
    Overflow,
    TrailingInput,
    Depth,
    Unbound,
    CarNonEmpty,
    CdrNonEmpty,
    /// A pair contains an arena handle outside the live slot range.
    InvalidHandle,
    /// The bounded arena has no free slot.
    OutOfMemory,
    Arity {
        form: Form,
        expected: u16,
        received: u16,
    },
}

impl Error {
    /// SENS physical witnesses use exit 1 for a semantic rejection.
    pub fn exit_code(self) -> u32 {
        1
    }
}

/// Temporary collector state; it is never represented as a Lisp value.
#[derive(Clone, Copy, PartialEq, Eq)]
enum GcColor {
    White,
    Gray,
    Black,
}

/// Allocation-free value arena. Indices are handles, never raw addresses.
pub struct Arena {
    slots: [Value; ARENA_CAPACITY],
    len: usize,
}

impl Arena {
    pub const fn new() -> Self {
        Self {
            slots: [Value::Nil; ARENA_CAPACITY],
            len: 0,
        }
    }

    fn push(&mut self, value: Value) -> Result<u16, Error> {
        if self.len >= ARENA_CAPACITY {
            return Err(Error::OutOfMemory);
        }
        let index = self.len;
        self.slots[index] = value;
        self.len += 1;
        Ok(index as u16)
    }

    pub fn get(&self, index: u16) -> Value {
        self.slots[index as usize]
    }

    /// Trace and compact the arena to the transitive closure of `roots`.
    ///
    /// Every copied `Value` that will be used after this call must be present
    /// in `roots`. Pair handles in the arena and in the root slice are
    /// rewritten to their compacted indices. A copied value omitted from the
    /// root slice is not protected and must not be used after collection.
    ///
    /// The mark phase is tri-colour: White = unseen, Gray = queued,
    /// Black = fully traced. `Nil` is an ordinary Lisp value and survives
    /// whenever reachable. All scratch storage is fixed-capacity and the
    /// collector performs no allocation.
    ///
    /// Returns the number of unreachable slots reclaimed.
    pub fn collect(&mut self, roots: &mut [Value]) -> Result<usize, Error> {
        const UNMAPPED: u16 = u16::MAX;

        fn mark(
            handle: u16,
            old_len: usize,
            colors: &mut [GcColor; ARENA_CAPACITY],
            forwarding: &mut [u16; ARENA_CAPACITY],
            worklist: &mut [u16; ARENA_CAPACITY],
            worklist_len: &mut usize,
            live_len: &mut usize,
        ) -> Result<(), Error> {
            let index = handle as usize;
            if index >= old_len {
                return Err(Error::InvalidHandle);
            }
            if colors[index] == GcColor::White {
                if *live_len >= ARENA_CAPACITY || *worklist_len >= ARENA_CAPACITY {
                    return Err(Error::Overflow);
                }
                colors[index] = GcColor::Gray;
                forwarding[index] = *live_len as u16;
                *live_len += 1;
                worklist[*worklist_len] = handle;
                *worklist_len += 1;
            }
            Ok(())
        }

        fn relocated_handle(
            handle: u16,
            forwarding: &[u16; ARENA_CAPACITY],
        ) -> Result<u16, Error> {
            forwarding
                .get(handle as usize)
                .copied()
                .filter(|mapped| *mapped != u16::MAX)
                .ok_or(Error::InvalidHandle)
        }

        fn relocate_value(
            value: Value,
            forwarding: &[u16; ARENA_CAPACITY],
        ) -> Result<Value, Error> {
            match value {
                Value::Pair(car, cdr) => Ok(Value::Pair(
                    relocated_handle(car, forwarding)?,
                    relocated_handle(cdr, forwarding)?,
                )),
                other => Ok(other),
            }
        }

        let old_len = self.len;
        let mut colors = [GcColor::White; ARENA_CAPACITY];
        let mut forwarding = [UNMAPPED; ARENA_CAPACITY];
        let mut worklist = [0u16; ARENA_CAPACITY];
        let mut worklist_len = 0usize;
        let mut live_len = 0usize;

        // Seed the trace from every explicit root. Scalar values have no edges.
        for root in roots.iter().copied() {
            if let Value::Pair(car, cdr) = root {
                mark(
                    car,
                    old_len,
                    &mut colors,
                    &mut forwarding,
                    &mut worklist,
                    &mut worklist_len,
                    &mut live_len,
                )?;
                mark(
                    cdr,
                    old_len,
                    &mut colors,
                    &mut forwarding,
                    &mut worklist,
                    &mut worklist_len,
                    &mut live_len,
                )?;
            }
        }

        // Drain the Gray worklist iteratively. Mark each cell Black only after
        // both child edges have been validated and shaded.
        let mut cursor = 0usize;
        while cursor < worklist_len {
            let source = worklist[cursor] as usize;
            cursor += 1;
            if colors[source] != GcColor::Gray {
                return Err(Error::InvalidHandle);
            }
            if let Value::Pair(car, cdr) = self.slots[source] {
                mark(
                    car,
                    old_len,
                    &mut colors,
                    &mut forwarding,
                    &mut worklist,
                    &mut worklist_len,
                    &mut live_len,
                )?;
                mark(
                    cdr,
                    old_len,
                    &mut colors,
                    &mut forwarding,
                    &mut worklist,
                    &mut worklist_len,
                    &mut live_len,
                )?;
            }
            colors[source] = GcColor::Black;
        }

        // Build the compacted image off to the side. No arena or root mutation
        // occurs until every reachable edge has passed handle validation.
        let mut compacted = [Value::Nil; ARENA_CAPACITY];
        for old_index in 0..old_len {
            if colors[old_index] == GcColor::Black {
                let new_index = forwarding[old_index];
                compacted[new_index as usize] =
                    relocate_value(self.slots[old_index], &forwarding)?;
            }
        }
        for root in roots.iter().copied() {
            let _ = relocate_value(root, &forwarding)?;
        }

        // All relocations are now validated; applying them cannot fail.
        for root in roots.iter_mut() {
            *root = relocate_value(*root, &forwarding)?;
        }
        let reclaimed = old_len - live_len;
        self.slots = compacted;
        self.len = live_len;
        Ok(reclaimed)
    }

    /// Render into a caller-owned buffer. Returns the exact byte count.
    pub fn render(&self, value: Value, out: &mut [u8], depth: usize) -> Result<usize, Error> {
        if depth > MAX_DEPTH {
            return Err(Error::Depth);
        }
        let mut used = 0usize;
        match value {
            Value::Nil => push_bytes(out, &mut used, b"()")?,
            Value::Predicate(true) => push_bytes(out, &mut used, b"1")?,
            Value::Predicate(false) => push_bytes(out, &mut used, b"0")?,
            Value::Atom(_, _) => return Err(Error::Unadmitted),
            Value::Word(word) => write_word(out, &mut used, word)?,
            Value::Pair(car, cdr) => {
                push_bytes(out, &mut used, b"(")?;
                self.render_into(self.get(car), out, &mut used, depth + 1)?;
                let mut tail = self.get(cdr);
                loop {
                    match tail {
                        Value::Nil => {
                            push_bytes(out, &mut used, b")")?;
                            break;
                        }
                        Value::Pair(next_car, next_cdr) => {
                            push_bytes(out, &mut used, b" ")?;
                            self.render_into(self.get(next_car), out, &mut used, depth + 1)?;
                            tail = self.get(next_cdr);
                        }
                        other => {
                            push_bytes(out, &mut used, b" . ")?;
                            self.render_into(other, out, &mut used, depth + 1)?;
                            push_bytes(out, &mut used, b")")?;
                            break;
                        }
                    }
                }
            }
        }
        Ok(used)
    }

    fn render_into(
        &self,
        value: Value,
        out: &mut [u8],
        used: &mut usize,
        depth: usize,
    ) -> Result<(), Error> {
        let written = self.render(value, &mut out[*used..], depth)?;
        *used += written;
        Ok(())
    }
}

fn write_word(out: &mut [u8], used: &mut usize, word: u8) -> Result<(), Error> {
    if word > 127 {
        return Err(Error::Unadmitted);
    }
    for shift in (0..7).rev() {
        push_byte(out, used, if (word >> shift) & 1 == 1 { b'1' } else { b'0' })?;
    }
    Ok(())
}

fn push_byte(out: &mut [u8], used: &mut usize, byte: u8) -> Result<(), Error> {
    if *used >= out.len() {
        return Err(Error::Overflow);
    }
    out[*used] = byte;
    *used += 1;
    Ok(())
}

fn push_bytes(out: &mut [u8], used: &mut usize, bytes: &[u8]) -> Result<(), Error> {
    for byte in bytes {
        push_byte(out, used, *byte)?;
    }
    Ok(())
}

fn push_decimal(out: &mut [u8], used: &mut usize, number: u16) -> Result<(), Error> {
    let mut buffer = [0u8; 5];
    let mut length = 0usize;
    let mut value = number;
    loop {
        buffer[length] = b'0' + (value % 10) as u8;
        length += 1;
        value /= 10;
        if value == 0 {
            break;
        }
    }
    for index in (0..length).rev() {
        push_byte(out, used, buffer[index])?;
    }
    Ok(())
}

const TAK: &[u8] = b"\xD1\x82\xD0\xB0\xD0\xBA";
const NI: &[u8] = b"\xD0\xBD\xD1\x96";
const QUOTE: &[u8] = "як-є".as_bytes();
const FIRST: &[u8] = "перше".as_bytes();
const REST: &[u8] = "решта".as_bytes();
const CONS: &[u8] = "сполучити".as_bytes();
const ATOM: &[u8] = "атом?".as_bytes();

/// Pinned D7 projection: seven exact coordinates from the witness, keyed by
/// UTF-8 bytes. This is an oracle table, not an alphabet or a Unicode law.
fn d7_coordinate(pair: [u8; 2]) -> Option<u8> {
    match pair {
        [0xD0, 0xB0] => Some(102), // а
        [0xD0, 0xB5] => Some(116), // е
        [0xD0, 0xBF] => Some(103), // п
        [0xD0, 0xBA] => Some(114), // к
        [0xD1, 0x81] => Some(99),  // с
        [0xD1, 0x82] => Some(110), // т
        [0xD1, 0x96] => Some(115), // і
        _ => None,
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Token {
    Open,
    Close,
    Atom(u16, u16),
}

fn skip_ws(input: &[u8], pos: &mut usize) {
    while *pos < input.len() && matches!(input[*pos], b' ' | b'\t' | b'\n' | b'\r') {
        *pos += 1;
    }
}

fn next_token(input: &[u8], pos: &mut usize) -> Result<Token, Error> {
    skip_ws(input, pos);
    if *pos >= input.len() {
        return Err(Error::Unadmitted);
    }
    match input[*pos] {
        b'(' => {
            *pos += 1;
            Ok(Token::Open)
        }
        b')' => {
            *pos += 1;
            Ok(Token::Close)
        }
        _ => {
            let start = *pos;
            while *pos < input.len()
                && !matches!(input[*pos], b' ' | b'\t' | b'\n' | b'\r' | b'(' | b')')
            {
                *pos += 1;
            }
            if start == *pos {
                return Err(Error::Unadmitted);
            }
            Ok(Token::Atom(start as u16, (*pos - start) as u16))
        }
    }
}

/// Append one element to a proper list using arena slots for the tail.
///
/// Each node stores its element in one slot and its current tail in another.
/// Extending a list rewrites only the previous tail slot, so list length is
/// bounded by arena capacity rather than a separate temporary element array.
fn append_list_element(
    arena: &mut Arena,
    head: &mut Value,
    tail_slot: &mut Option<u16>,
    element: Value,
) -> Result<(), Error> {
    let car_slot = arena.push(element)?;
    let cdr_slot = arena.push(Value::Nil)?;
    let pair = Value::Pair(car_slot, cdr_slot);

    if let Some(previous_tail) = *tail_slot {
        arena.slots[previous_tail as usize] = pair;
    } else {
        *head = pair;
    }
    *tail_slot = Some(cdr_slot);
    Ok(())
}

fn parse_expr(
    input: &[u8],
    pos: &mut usize,
    arena: &mut Arena,
    depth: usize,
) -> Result<Value, Error> {
    if depth > MAX_DEPTH {
        return Err(Error::Depth);
    }
    match next_token(input, pos)? {
        Token::Close => Err(Error::Unadmitted),
        Token::Atom(start, len) => Ok(Value::Atom(start, len)),
        Token::Open => {
            skip_ws(input, pos);
            if *pos < input.len() && input[*pos] == b')' {
                *pos += 1;
                return Ok(Value::Nil);
            }

            let mut head = Value::Nil;
            let mut tail_slot = None;
            loop {
                let element = parse_expr(input, pos, arena, depth + 1)?;
                append_list_element(arena, &mut head, &mut tail_slot, element)?;
                skip_ws(input, pos);
                if *pos < input.len() && input[*pos] == b')' {
                    *pos += 1;
                    break;
                }
                if *pos >= input.len() {
                    return Err(Error::Unadmitted);
                }
            }
            Ok(head)
        }
    }
}

fn atom_bytes<'a>(input: &'a [u8], value: Value) -> Result<&'a [u8], Error> {
    match value {
        Value::Atom(start, len) => {
            let from = start as usize;
            let to = from.checked_add(len as usize).ok_or(Error::Unadmitted)?;
            input.get(from..to).ok_or(Error::Unadmitted)
        }
        _ => Err(Error::Unadmitted),
    }
}

/// Count every argument, retaining only the two handles needed by current forms.
/// Arity validation still sees the full list; no fixed argument-count buffer exists.
fn collect_args(arena: &Arena, tail: Value) -> Result<([u16; 2], usize), Error> {
    let mut args = [0u16; 2];
    let mut count = 0usize;
    let mut cursor = tail;
    loop {
        match cursor {
            Value::Nil => return Ok((args, count)),
            Value::Pair(car, cdr) => {
                if count < args.len() {
                    args[count] = car;
                }
                count = count.checked_add(1).ok_or(Error::Overflow)?;
                cursor = arena.get(cdr);
            }
            _ => return Err(Error::Unadmitted),
        }
    }
}

fn arity(form: Form, expected: u16, received: usize) -> Result<(), Error> {
    let received = u16::try_from(received).map_err(|_| Error::Overflow)?;
    if received == expected {
        Ok(())
    } else {
        Err(Error::Arity {
            form,
            expected,
            received,
        })
    }
}

fn project_name(input: &[u8], arena: &mut Arena, value: Value) -> Result<Value, Error> {
    let bytes = atom_bytes(input, value)?;
    let mut head = Value::Nil;
    let mut tail_slot = None;
    let mut index = 0usize;
    while index < bytes.len() {
        let pair = [bytes[index], *bytes.get(index + 1).ok_or(Error::Unadmitted)?];
        let coordinate = d7_coordinate(pair).ok_or(Error::Unadmitted)?;
        append_list_element(
            arena,
            &mut head,
            &mut tail_slot,
            Value::Word(coordinate),
        )?;
        index += 2;
    }
    Ok(head)
}

fn quote_project(
    input: &[u8],
    arena: &mut Arena,
    value: Value,
    depth: usize,
) -> Result<Value, Error> {
    if depth > MAX_DEPTH {
        return Err(Error::Depth);
    }
    match value {
        Value::Nil | Value::Word(_) => Ok(value),
        Value::Atom(_, _) => project_name(input, arena, value),
        Value::Predicate(_) => Err(Error::Unadmitted),
        Value::Pair(car, cdr) => {
            let projected_car = quote_project(input, arena, arena.get(car), depth + 1)?;
            let projected_cdr = quote_project(input, arena, arena.get(cdr), depth + 1)?;
            let car_index = arena.push(projected_car)?;
            let cdr_index = arena.push(projected_cdr)?;
            arena.push(Value::Pair(car_index, cdr_index))?;
            Ok(Value::Pair(car_index, cdr_index))
        }
    }
}

fn evaluate_value(
    input: &[u8],
    arena: &mut Arena,
    value: Value,
    depth: usize,
) -> Result<Value, Error> {
    if depth > MAX_DEPTH {
        return Err(Error::Depth);
    }
    match value {
        Value::Nil | Value::Predicate(_) | Value::Word(_) => Ok(value),
        Value::Atom(_, _) => {
            let bytes = atom_bytes(input, value)?;
            if bytes == TAK {
                Ok(Value::Predicate(true))
            } else if bytes == NI {
                Ok(Value::Predicate(false))
            } else {
                Err(Error::Unbound)
            }
        }
        Value::Pair(car, cdr) => {
            let head = atom_bytes(input, arena.get(car))?;
            let (args, count) = collect_args(arena, arena.get(cdr))?;

            if head == QUOTE {
                arity(Form::Quote, 1, count)?;
                quote_project(input, arena, arena.get(args[0]), depth + 1)
            } else if head == FIRST {
                arity(Form::Selector, 1, count)?;
                match evaluate_value(input, arena, arena.get(args[0]), depth + 1)? {
                    Value::Pair(car_index, _) => Ok(arena.get(car_index)),
                    _ => Err(Error::CarNonEmpty),
                }
            } else if head == REST {
                arity(Form::Selector, 1, count)?;
                match evaluate_value(input, arena, arena.get(args[0]), depth + 1)? {
                    Value::Pair(_, cdr_index) => Ok(arena.get(cdr_index)),
                    _ => Err(Error::CdrNonEmpty),
                }
            } else if head == CONS {
                arity(Form::Cons, 2, count)?;
                let first = evaluate_value(input, arena, arena.get(args[0]), depth + 1)?;
                let second = evaluate_value(input, arena, arena.get(args[1]), depth + 1)?;
                let first_index = arena.push(first)?;
                let second_index = arena.push(second)?;
                arena.push(Value::Pair(first_index, second_index))?;
                Ok(Value::Pair(first_index, second_index))
            } else if head == ATOM {
                arity(Form::Atom, 1, count)?;
                let argument = evaluate_value(input, arena, arena.get(args[0]), depth + 1)?;
                Ok(Value::Predicate(!matches!(argument, Value::Pair(_, _))))
            } else {
                Err(Error::Unbound)
            }
        }
    }
}

/// Read, evaluate and return the resulting value plus its backing arena.
pub fn evaluate(input: &[u8]) -> Result<(Arena, Value), Error> {
    let mut arena = Arena::new();
    let mut pos = 0usize;
    let parsed = parse_expr(input, &mut pos, &mut arena, 0)?;
    skip_ws(input, &mut pos);
    if pos != input.len() {
        return Err(Error::TrailingInput);
    }
    let value = evaluate_value(input, &mut arena, parsed, 0)?;

    // Collect only after Reader and evaluator have returned: their local
    // temporaries are dead, and this one-expression API has exactly one
    // managed root. Return the relocated root produced by compaction.
    let mut roots = [value];
    arena.collect(&mut roots)?;
    Ok((arena, roots[0]))
}

/// Read, evaluate and render byte-exactly into `out`.
pub fn evaluate_to_bytes(input: &[u8], out: &mut [u8]) -> Result<usize, Error> {
    let (arena, value) = evaluate(input)?;
    arena.render(value, out, 0)
}

const REJECTION_PREFIX: &[u8] = b"sens: current SENS execution rejected: ";
const CAR_MESSAGE: &[u8] = b"car expects a non-empty list \xc2\xb7 car ochikuie neporozhnii spysok \xc2\xb7 car erwartet eine nicht leere Liste [physical_form_index=0 physical_word_start=0 physical_word_end=5] \xc2\xb7 at / pozytsiia / Stelle 0..5\n";
const CDR_MESSAGE: &[u8] = b"cdr expects a non-empty list \xc2\xb7 cdr ochikuie neporozhnii spysok \xc2\xb7 cdr erwartet eine nicht leere Liste [physical_form_index=0 physical_word_start=0 physical_word_end=5] \xc2\xb7 at / pozytsiia / Stelle 0..5\n";
const QUOTE_PREFIX: &[u8] = b"D3:001: expected / ochikuvalosia / erwartet 1; received / otrymano / erhalten ";
const QUOTE_SUFFIX: &[u8] = b" [physical_form_index=0 physical_word_start=0 physical_word_end=3] \xc2\xb7 at / pozytsiia / Stelle 0..3\n";
const ATOM_PREFIX: &[u8] = b"010: expected 1 arguments; received ";
const ATOM_SUFFIX: &[u8] = b" [physical_form_index=0 physical_word_start=0 physical_word_end=7] \xc2\xb7 at / pozytsiia / Stelle 0..7\n";
const CONS_PREFIX: &[u8] = b"111: expected 2 arguments; received ";
const CONS_SUFFIX: &[u8] = b" [physical_form_index=0 physical_word_start=0 physical_word_end=5] \xc2\xb7 at / pozytsiia / Stelle 0..5\n";

/// Render the pinned SENS rejection text for witness-compared negatives.
/// Other fail-closed conditions receive a substrate diagnostic instead.
pub fn write_error_stderr(error: &Error, out: &mut [u8]) -> Result<usize, Error> {
    let mut used = 0usize;
    match error {
        Error::CarNonEmpty => {
            push_bytes(out, &mut used, REJECTION_PREFIX)?;
            push_bytes(out, &mut used, CAR_MESSAGE)?;
        }
        Error::CdrNonEmpty => {
            push_bytes(out, &mut used, REJECTION_PREFIX)?;
            push_bytes(out, &mut used, CDR_MESSAGE)?;
        }
        Error::Arity {
            form,
            expected,
            received,
        } => {
            push_bytes(out, &mut used, REJECTION_PREFIX)?;
            match form {
                Form::Quote => {
                    push_bytes(out, &mut used, QUOTE_PREFIX)?;
                    push_decimal(out, &mut used, *received)?;
                    push_bytes(out, &mut used, QUOTE_SUFFIX)?;
                }
                Form::Atom => {
                    push_bytes(out, &mut used, ATOM_PREFIX)?;
                    push_decimal(out, &mut used, *received)?;
                    push_bytes(out, &mut used, ATOM_SUFFIX)?;
                }
                Form::Cons => {
                    push_bytes(out, &mut used, CONS_PREFIX)?;
                    push_decimal(out, &mut used, *received)?;
                    push_bytes(out, &mut used, CONS_SUFFIX)?;
                }
                Form::Selector => {
                    push_bytes(out, &mut used, b"WSM-CORE-ARITY: expected 1; received ")?;
                    push_decimal(out, &mut used, *received)?;
                    push_byte(out, &mut used, b'\n')?;
                }
            }
            let _ = expected;
        }
        Error::OutOfMemory => push_bytes(out, &mut used, b"WSM-CORE-OOM\n")?,
        Error::InvalidHandle => {
            push_bytes(out, &mut used, b"WSM-CORE-INVALID-HANDLE\n")?
        }
        _ => push_bytes(out, &mut used, b"WSM-CORE-FAIL-CLOSED\n")?,
    }
    Ok(used)
}

#[cfg(test)]
extern crate alloc;

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::boxed::Box;

    fn rejected(input: &[u8]) -> Result<&'static [u8], Error> {
        let mut out = [0u8; STDERR_CAPACITY];
        let error = match evaluate(input) {
            Ok(_) => return Err(Error::Unadmitted),
            Err(error) => error,
        };
        let length = write_error_stderr(&error, &mut out)?;
        Ok(Box::leak(out[..length].to_vec().into_boxed_slice()))
    }

    #[test]
    fn pinned_positive_records() {
        let cases: &[(&[u8], &[u8])] = &[
            (b"()", b"()\n"),
            (TAK, b"1\n"),
            (NI, b"0\n"),
            ("(як-є ())".as_bytes(), b"()\n"),
            ("(як-є (()))".as_bytes(), b"(())\n"),
            ("(як-є кіт)".as_bytes(), b"(1110010 1110011 1101110)\n"),
            ("(як-є так)".as_bytes(), b"(1101110 1100110 1110010)\n"),
            (
                "(як-є (кіт пес))".as_bytes(),
                b"((1110010 1110011 1101110) (1100111 1110100 1100011))\n",
            ),
            (
                "(перше (як-є (кіт пес)))".as_bytes(),
                b"(1110010 1110011 1101110)\n",
            ),
            (
                "(решта (як-є (кіт пес)))".as_bytes(),
                b"((1100111 1110100 1100011))\n",
            ),
            ("(сполучити так ())".as_bytes(), b"(1)\n"),
            ("(сполучити так ні)".as_bytes(), b"(1 . 0)\n"),
            ("(перше (сполучити ні ()))".as_bytes(), b"0\n"),
            ("(решта (сполучити так ()))".as_bytes(), b"()\n"),
            ("(атом? ())".as_bytes(), b"1\n"),
            ("(атом? ні)".as_bytes(), b"1\n"),
            ("(атом? (як-є (кіт)))".as_bytes(), b"0\n"),
            ("(атом? (перше (сполучити ні ())))".as_bytes(), b"1\n"),
            ("(атом? (сполучити так ()))".as_bytes(), b"0\n"),
        ];
        for (source, expected_with_newline) in cases {
            let mut buffer = [0u8; OUTPUT_CAPACITY];
            let length = evaluate_to_bytes(source, &mut buffer).unwrap_or_else(|error| {
                panic!("{} rejected: {:?}", core::str::from_utf8(source).unwrap(), error)
            });
            buffer[length] = b'\n';
            assert_eq!(
                &buffer[..length + 1],
                *expected_with_newline,
                "source {}",
                core::str::from_utf8(source).unwrap()
            );
        }
    }

    #[test]
    fn pinned_negative_records() {
        let cases: &[(&[u8], &[u8])] = &[
            ("(перше ())".as_bytes(), b"sens: current SENS execution rejected: car expects a non-empty list \xc2\xb7 car ochikuie neporozhnii spysok \xc2\xb7 car erwartet eine nicht leere Liste [physical_form_index=0 physical_word_start=0 physical_word_end=5] \xc2\xb7 at / pozytsiia / Stelle 0..5\n"),
            ("(решта ні)".as_bytes(), b"sens: current SENS execution rejected: cdr expects a non-empty list \xc2\xb7 cdr ochikuie neporozhnii spysok \xc2\xb7 cdr erwartet eine nicht leere Liste [physical_form_index=0 physical_word_start=0 physical_word_end=5] \xc2\xb7 at / pozytsiia / Stelle 0..5\n"),
            ("(сполучити так)".as_bytes(), b"sens: current SENS execution rejected: 111: expected 2 arguments; received 1 [physical_form_index=0 physical_word_start=0 physical_word_end=5] \xc2\xb7 at / pozytsiia / Stelle 0..5\n"),
            ("(як-є)".as_bytes(), b"sens: current SENS execution rejected: D3:001: expected / ochikuvalosia / erwartet 1; received / otrymano / erhalten 0 [physical_form_index=0 physical_word_start=0 physical_word_end=3] \xc2\xb7 at / pozytsiia / Stelle 0..3\n"),
            ("(атом? так ні)".as_bytes(), b"sens: current SENS execution rejected: 010: expected 1 arguments; received 2 [physical_form_index=0 physical_word_start=0 physical_word_end=7] \xc2\xb7 at / pozytsiia / Stelle 0..7\n"),
        ];
        for (source, expected) in cases {
            assert_eq!(
                rejected(source).unwrap_or_else(|error| panic!("{:?}", error)),
                *expected,
                "source {}",
                core::str::from_utf8(source).unwrap()
            );
        }
    }

    #[test]
    fn unadmitted_input_fails_closed() {
        assert!(evaluate(b"(+ 1 2)").is_err());
        assert!(evaluate("(як-є ё)".as_bytes()).is_err());
        assert!(evaluate(b"(() ) trailing").is_err());
    }

    #[test]
    fn d7_name_projection_accepts_more_than_sixteen_coordinates() {
        let mut source = alloc::string::String::from("(як-є ");
        for _ in 0..6 {
            source.push_str("так");
        }
        source.push(')');

        let (arena, root) = evaluate(source.as_bytes()).unwrap();
        let mut cursor = root;
        let mut count = 0usize;
        loop {
            match cursor {
                Value::Nil => break,
                Value::Pair(_, cdr) => {
                    count += 1;
                    cursor = arena.get(cdr);
                }
                _ => panic!("D7 projection must remain a proper list"),
            }
        }
        assert_eq!(count, 18);

        let mut output = [0u8; OUTPUT_CAPACITY];
        let length = arena.render(root, &mut output, 0).unwrap();
        assert_eq!(length, 145);
    }

    #[test]
    fn parser_and_argument_walker_accept_seventeen_arguments_before_exact_arity_error() {
        let mut source = alloc::string::String::from("(сполучити");
        for _ in 0..17 {
            source.push_str(" так");
        }
        source.push(')');

        match evaluate(source.as_bytes()) {
            Err(Error::Arity {
                form: Form::Cons,
                expected: 2,
                received: 17,
            }) => {}
            Err(_) => panic!("expected exact arity error for seventeen arguments"),
            Ok(_) => panic!("seventeen-argument cons must be rejected"),
        }
    }

    #[test]
    fn arena_collect_preserves_nil_and_rewrites_shared_pair_graph() {
        let mut arena = Arena::new();
        let nil = arena.push(Value::Nil).unwrap();
        let word = arena.push(Value::Word(42)).unwrap();
        let _garbage = arena.push(Value::Word(7)).unwrap();
        let nested = arena.push(Value::Pair(nil, word)).unwrap();
        let mut roots = [Value::Pair(nested, nil), Value::Pair(word, nested)];

        assert_eq!(arena.collect(&mut roots), Ok(1));
        assert_eq!(arena.len, 3);
        assert_eq!(arena.get(0), Value::Pair(1, 2));
        assert_eq!(arena.get(1), Value::Nil);
        assert_eq!(arena.get(2), Value::Word(42));
        assert_eq!(roots, [Value::Pair(0, 1), Value::Pair(2, 0)]);

        // A reclaimed slot is immediately reusable by the bounded allocator.
        assert_eq!(arena.push(Value::Word(9)), Ok(3));
    }

    #[test]
    fn arena_collect_rejects_invalid_roots_without_mutating_state() {
        let mut arena = Arena::new();
        arena.push(Value::Word(5)).unwrap();
        let mut roots = [Value::Pair(0, 1)];

        assert_eq!(arena.collect(&mut roots), Err(Error::InvalidHandle));
        assert_eq!(arena.len, 1);
        assert_eq!(arena.get(0), Value::Word(5));
        assert_eq!(roots, [Value::Pair(0, 1)]);
    }

    #[test]
    fn arena_collect_with_no_roots_reclaims_every_slot() {
        let mut arena = Arena::new();
        arena.push(Value::Nil).unwrap();
        arena.push(Value::Word(5)).unwrap();
        let mut roots: [Value; 0] = [];

        assert_eq!(arena.collect(&mut roots), Ok(2));
        assert_eq!(arena.len, 0);
        assert_eq!(arena.push(Value::Nil), Ok(0));
    }

    #[test]
    fn arena_collect_traces_rooted_cycles_and_reclaims_unrooted_cycles() {
        let mut arena = Arena::new();
        let first = arena.push(Value::Nil).unwrap();
        let second = arena.push(Value::Nil).unwrap();
        arena.slots[first as usize] = Value::Pair(second, second);
        arena.slots[second as usize] = Value::Pair(first, first);
        let mut roots = [Value::Pair(first, second)];

        assert_eq!(arena.collect(&mut roots), Ok(0));
        assert_eq!(arena.len, 2);
        assert_eq!(arena.get(0), Value::Pair(1, 1));
        assert_eq!(arena.get(1), Value::Pair(0, 0));
        assert_eq!(roots, [Value::Pair(0, 1)]);

        let mut unrooted = Arena::new();
        let a = unrooted.push(Value::Nil).unwrap();
        let b = unrooted.push(Value::Nil).unwrap();
        unrooted.slots[a as usize] = Value::Pair(b, b);
        unrooted.slots[b as usize] = Value::Pair(a, a);
        let mut no_roots: [Value; 0] = [];
        assert_eq!(unrooted.collect(&mut no_roots), Ok(2));
        assert_eq!(unrooted.len, 0);
    }

    #[test]
    fn arena_collect_traces_a_full_graph_iteratively_and_preserves_oom() {
        let mut arena = Arena::new();
        let mut tail = arena.push(Value::Nil).unwrap();
        for _ in 1..ARENA_CAPACITY {
            tail = arena.push(Value::Pair(tail, tail)).unwrap();
        }
        let mut roots = [Value::Pair(tail, tail)];

        assert_eq!(arena.collect(&mut roots), Ok(0));
        assert_eq!(arena.len, ARENA_CAPACITY);
        assert_eq!(roots, [Value::Pair(0, 0)]);
        assert_eq!(arena.get(0), Value::Pair(1, 1));
        assert_eq!(arena.push(Value::Nil), Err(Error::OutOfMemory));

        let mut diagnostic = [0u8; STDERR_CAPACITY];
        let length = write_error_stderr(&Error::OutOfMemory, &mut diagnostic).unwrap();
        assert_eq!(&diagnostic[..length], b"WSM-CORE-OOM\n");
    }

    #[test]
    fn evaluate_collects_intermediate_nodes_after_result_is_complete() {
        let (arena, value) = evaluate("(перше (сполучити так ()))".as_bytes()).unwrap();

        assert_eq!(value, Value::Predicate(true));
        assert_eq!(arena.len, 0);
    }

    #[test]
    fn arena_collect_preserves_evaluator_output() {
        let source = "(як-є (кіт пес))".as_bytes();
        let (mut arena, value) = evaluate(source).unwrap();
        let mut before = [0u8; OUTPUT_CAPACITY];
        let before_len = arena.render(value, &mut before, 0).unwrap();
        let mut roots = [value];

        assert_eq!(arena.collect(&mut roots), Ok(0));

        let mut after = [0u8; OUTPUT_CAPACITY];
        let after_len = arena.render(roots[0], &mut after, 0).unwrap();
        assert_eq!(&after[..after_len], &before[..before_len]);
    }
}

#[cfg(any(target_os = "none", test))]
pub mod regions;
// viewtree залежить від regions, тому ділить із ним той самий гейт:
// на хості без тестів модулів немає, і посилання crate::regions не існує.
#[cfg(any(target_os = "none", test))]
pub mod viewtree;
pub mod uart;
