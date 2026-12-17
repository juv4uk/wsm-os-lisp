# ===========================================================================
# nucleus-witness-gc-wire-certified-fixture.s
# #64 GC-ROOT-MAP-CONSUME-1 / #61 GC-ROOT-PROTOCOL-1:
# consume a CML_GC_ROOT_MAP_V1 record at the real allocation boundary.
#
# At the mapped cons safepoint two distinct heap Words are live:
#   A is passed in %rsi; B is not passed to wsm_cons and lives only at
#   caller stack offset +8. %rdx carries an immediate scalar.
# Afterward A moves to %rdx for the closure safepoint; no duplicate stack
# root remains. This is root-location evidence, not a running collector.
# ===========================================================================
.text
.globl wsm_entry
.type wsm_entry, @function
wsm_entry:
    pushq %r12
    subq $64, %rsp
    movq %rdi, %r12

.Lpc_base:
    movq %r12, %rdi
    leaq .Lwire(%rip), %rsi
    leaq .Lbindings(%rip), %rdx
    movl $2, %ecx
    call wsm_gc_wire_register

    # Allocate A at an unmapped site, then retain its Word in local slot 0.
    movq %r12, %rdi
    movabsq $12, %rsi
    movabsq $20, %rdx
    call wsm_cons
.Lunmapped_a:
    movq %rax, 0(%rsp)
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax                   # absent metadata = NOT-A-SAFEPOINT
    jne .Lbad_state

    # Allocate B at another unmapped site. B's only live location at the
    # mapped safepoint below will be stack slot +8, not an allocator argument.
    movq %r12, %rdi
    movabsq $28, %rsi
    movabsq $36, %rdx
    call wsm_cons
.Lunmapped_b:
    movq %rax, 8(%rsp)
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax                   # still no map for this return PC
    jne .Lbad_state

    # A is now live only in %rsi; clear its old stack copy.
    # B remains live only at +8. %rdx carries an immediate, not a Word root.
    movq 0(%rsp), %rsi
    movq $0, 0(%rsp)
    movq %r12, %rdi
    movabsq $44, %rdx
    call wsm_cons
.Lsite_cons:
    # The returned cell C contains A in its car. Recover A through the value
    # graph instead of depending on %rsi being preserved by the allocator.
    movq %rax, %rsi
    movq %r12, %rdi
    call wsm_car
    movq %rax, %rdx                # retain A for the later closure safepoint
    movq %rax, %rsi
    movq %r12, %rdi
    call wsm_car
    cmpq $12, %rax
    jne .Lbad_value

    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $1, %eax                   # CERTIFIED
    jne .Lbad_state
    movq %r12, %rdi
    call wsm_gc_safepoint_captures
    cmpq $1, %rax
    jne .Lbad_count

    # The single stack root must be caller_rsp_at_call + 8, where B lives.
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
    cmpl $1, %eax
    jne .Lbad_state
    leaq 8(%rsp), %rax
    movq %rax, 24(%rsp)
    movq %r12, %rdi
    xorl %esi, %esi
    call wsm_gc_safepoint_stack_root
    cmpq 24(%rsp), %rax
    jne .Lbad_state

    # B was not passed in %rsi/%rdx. Read it through the declared stack root
    # after the allocation, then retire that local reference.
    movq %r12, %rdi
    movq 8(%rsp), %rsi
    call wsm_car
    cmpq $28, %rax
    jne .Lbad_value
    movq $0, 8(%rsp)

    # A was recovered from C and retained only in the certified %rdx root.
    # B's stack slot has been retired above; no heap Word remains on the stack.
    movq %r12, %rdi
    movl $7, %esi
    call wsm_closure_new
.Lsite_closure:
    movq %rax, 48(%rsp)

    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $1, %eax
    jne .Lbad_state
    movq %r12, %rdi
    call wsm_gc_safepoint_captures
    cmpq $2, %rax
    jne .Lbad_count

    # Recover A from the closure environment so the serial result remains the
    # original (sym1 . sym2) pair. This accessor is not an allocation safepoint.
    movq %r12, %rdi
    movq 48(%rsp), %rsi
    call wsm_closure_environment
    addq $64, %rsp
    popq %r12
    ret

.Lbad_state:
    movq %r12, %rdi
    movl $4, %esi
    movq %rax, %rdx
    call wsm_fail

.Lbad_count:
    movq %r12, %rdi
    movl $4, %esi
    movq %rax, %rdx
    call wsm_fail

.Lbad_value:
    movq %r12, %rdi
    movl $4, %esi
    movq %rax, %rdx
    call wsm_fail
.size wsm_entry, .-wsm_entry

.section .rodata
.align 16
.Lwire:
    .long 0x4752434D                # "GCRM"
    .short 1                        # version
    .short 2                        # entry_count
    .long 32                        # stride
    .long 0                         # flags
    .quad .Lpc_base                 # pc_base
    .quad 0
    # entry 0: cons, %rsi root + one stack root at offset 8; %rdx is scalar
    .long 1
    .byte 1, 1, 0, 1
    .quad 64
    .long 8
    .long 0
    .quad 0
    # entry 1: closure, %rdx only, no stack roots
    .long 2
    .byte 2, 2, 0, 0
    .quad 0
    .long 0
    .long 0
    .quad 0
.align 16
.Lbindings:
    .long 1
    .long 0
    .quad .Lsite_cons
    .long 2
    .long 0
    .quad .Lsite_closure
.section .note.GNU-stack,"",@progbits
