#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

RUNTIME_OBJECT="$TMP_DIR/runtime.o"
as --64 "$ROOT_DIR/src/runtime.s" -o "$RUNTIME_OBJECT"

DEFINED="$(nm -g --defined-only "$RUNTIME_OBJECT" | awk '{print $3}')"
for symbol in wsm_rational_new wsm_rational_numerator wsm_rational_denominator; do
  grep -Fxq "$symbol" <<<"$DEFINED" || {
    echo "BOXED-RATIONAL-FAIL: missing runtime export $symbol" >&2
    exit 1
  }
done

cat >"$TMP_DIR/rational-harness.s" <<'ASM'
.section .bss
.balign 16
boxed_arena:
    .skip 4*24

.section .data
.balign 16
.globl saved_boot_info
saved_boot_info:
    .quad 0

runtime_context:
    .quad 0, 0, 0, 0, 0, 0
    .long 0
    .long 0
    .quad 0
    .quad failure_handler
    .quad 0, 0, 0, 0, 0, 0, 0
    .quad boxed_arena
    .quad 4
    .quad 2

.section .text
.globl _start
_start:
.if WSM_TEST_CASE == 0
    call wsm_predicate_bit_0
    cmpq $15, %rax
    jne .Lunexpected
    call wsm_predicate_bit_1
    cmpq $23, %rax
    jne .Lunexpected

    leaq runtime_context(%rip), %rdi
    movq $-14, %rsi
    movq $22, %rdx
    call wsm_rational_new
    cmpq $31, %rax
    jne .Lunexpected
    movq %rax, %r12

    leaq runtime_context(%rip), %rdi
    movq %r12, %rsi
    call wsm_rational_numerator
    cmpq $-14, %rax
    jne .Lunexpected
    leaq runtime_context(%rip), %rdi
    movq %r12, %rsi
    call wsm_rational_denominator
    cmpq $22, %rax
    jne .Lunexpected

    leaq runtime_context(%rip), %rdi
    movabsq $0x8000000000000000, %rsi
    movabsq $0x7fffffffffffffff, %rdx
    call wsm_rational_new
    cmpq $39, %rax
    jne .Lunexpected
    movq %rax, %r13

    leaq runtime_context(%rip), %rdi
    movq %r13, %rsi
    call wsm_rational_numerator
    movabsq $0x8000000000000000, %rcx
    cmpq %rcx, %rax
    jne .Lunexpected
    leaq runtime_context(%rip), %rdi
    movq %r13, %rsi
    call wsm_rational_denominator
    movabsq $0x7fffffffffffffff, %rcx
    cmpq %rcx, %rax
    jne .Lunexpected

    leaq runtime_context(%rip), %rdi
    movq %r12, %rsi
    call wsm_rational_numerator
    cmpq $-14, %rax
    jne .Lunexpected
    movl $0, %edi
    jmp .Lexit

.elseif WSM_TEST_CASE == 1
    # Existing PredicateBit handle 1 must not be decoded as Rational.
    leaq runtime_context(%rip), %rdi
    movq $15, %rsi
    call wsm_rational_numerator
    jmp .Lunexpected

.elseif WSM_TEST_CASE == 2
    # A valid Boxed handle carrying another kind is a Type error.
    leaq boxed_arena+48(%rip), %rax
    movq $1, (%rax)
    movq $3, runtime_context+144(%rip)
    leaq runtime_context(%rip), %rdi
    movq $31, %rsi
    call wsm_rational_numerator
    jmp .Lunexpected

.elseif WSM_TEST_CASE == 3
    # Handle 3 has not been allocated in this context.
    leaq runtime_context(%rip), %rdi
    movq $31, %rsi
    call wsm_rational_numerator
    jmp .Lunexpected

.elseif WSM_TEST_CASE == 4
    leaq runtime_context(%rip), %rdi
    movq $1, %rsi
    xorq %rdx, %rdx
    call wsm_rational_new
    jmp .Lunexpected

.elseif WSM_TEST_CASE == 5
    # The two reserved PredicateBit handles consume the whole table.
    movq $2, runtime_context+136(%rip)
    leaq runtime_context(%rip), %rdi
    movq $1, %rsi
    movq $1, %rdx
    call wsm_rational_new
    jmp .Lunexpected

.elseif WSM_TEST_CASE == 6
    # A corrupt length greater than capacity is an ABI violation, not OOM.
    movq $5, runtime_context+144(%rip)
    leaq runtime_context(%rip), %rdi
    movq $1, %rsi
    movq $1, %rdx
    call wsm_rational_new
    jmp .Lunexpected
.endif

.Lunexpected:
    movl $99, %edi
.Lexit:
    movl $60, %eax
    syscall

failure_handler:
    movl 48(%rdi), %edi
    addl $80, %edi
    movl $60, %eax
    syscall
    ud2

.section .note.GNU-stack,"",@progbits
ASM

for test_case in 0 1 2 3 4 5 6; do
  as --64 --defsym WSM_TEST_CASE="$test_case" "$TMP_DIR/rational-harness.s" -o "$TMP_DIR/harness-$test_case.o"
  ld -m elf_x86_64 -e _start -o "$TMP_DIR/rational-test-$test_case" \
    "$TMP_DIR/harness-$test_case.o" "$RUNTIME_OBJECT"

  set +e
  "$TMP_DIR/rational-test-$test_case"
  status=$?
  set -e

  case "$test_case" in
    0) expected=0 ;;
    1|2) expected=82 ;;       # Type = 2
    3|4|6) expected=84 ;;     # ABI violation = 4
    5) expected=81 ;;         # OutOfMemory = 1
    *) echo "BOXED-RATIONAL-FAIL: unknown test case $test_case" >&2; exit 1 ;;
  esac

  if [ "$status" -ne "$expected" ]; then
    printf 'BOXED-RATIONAL-FAIL: case=%s expected_exit=%s actual_exit=%s\n' \
      "$test_case" "$expected" "$status" >&2
    exit 1
  fi
done

printf 'BOXED-RATIONAL-RUNTIME-PASS: 7 native cases; exact i64 round-trip; handles 1/2 reserved; Type/ABI/OOM fail-closed.\n'
