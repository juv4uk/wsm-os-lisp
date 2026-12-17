# ===========================================================================
# nucleus-witness-gc-wire-empty-fixture.s
# #64 / #61: NOT-A-SAFEPOINT, a live root map, then CERTIFIED-EMPTY.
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

    # A and B are produced at unmapped sites; their pointer Words remain in
    # caller slots until A is moved to RSI and B is subsequently retired.
    movq %r12, %rdi
    movabsq $12, %rsi
    movabsq $20, %rdx
    call wsm_cons
.Lunmapped_a:
    movq %rax, 16(%rsp)
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax
    jne .Lbad
    movq %r12, %rdi
    movabsq $28, %rsi
    movabsq $36, %rdx
    call wsm_cons
.Lunmapped_b:
    movq %rax, 24(%rsp)
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax
    jne .Lbad

    # First certificate: A in RSI, B in caller slot +24.
    movq 16(%rsp), %rsi
    movq $0, 16(%rsp)
    movq %r12, %rdi
    movabsq $44, %rdx
    call wsm_cons
.Lsite_rootful:
    movq %rax, 32(%rsp)
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $1, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_register_mask
    cmpl $1, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
    cmpl $1, %eax
    jne .Lbad
    leaq 24(%rsp), %rax
    movq %rax, 40(%rsp)
    movq %r12, %rdi
    xorl %esi, %esi
    call wsm_gc_safepoint_stack_root
    cmpq 40(%rsp), %rax
    jne .Lbad

    movq %r12, %rdi
    movq 32(%rsp), %rsi
    call wsm_car
    movq %rax, %rsi
    movq %r12, %rdi
    call wsm_car
    cmpq $12, %rax
    jne .Lbad
    movq %r12, %rdi
    movq 24(%rsp), %rsi
    call wsm_car
    cmpq $28, %rax
    jne .Lbad

    # B is now dead but remains pointer-shaped. CERTIFIED-EMPTY must clear the
    # previous RSI mask, stack-root count, and both recorded stack addresses.
    movq %r12, %rdi
    movabsq $12, %rsi
    movabsq $20, %rdx
    call wsm_cons
.Lsite_empty:
    movq %rax, 0(%rsp)
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $4, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
    testl %eax, %eax
    jnz .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_register_mask
    testl %eax, %eax
    jnz .Lbad
    movq %r12, %rdi
    xorl %esi, %esi
    call wsm_gc_safepoint_stack_root
    testq %rax, %rax
    jnz .Lbad
    movq %r12, %rdi
    movl $1, %esi
    call wsm_gc_safepoint_stack_root
    testq %rax, %rax
    jnz .Lbad

    movq 0(%rsp), %rax
    addq $64, %rsp
    popq %r12
    ret

.Lbad:
    movq %r12, %rdi
    movl $4, %esi
    movq %rax, %rdx
    call wsm_fail
.size wsm_entry, .-wsm_entry

.section .rodata
.align 16
.Lwire:
    .long 0x4752434D
    .short 1
    .short 2
    .long 32
    .long 0
    .quad .Lpc_base
    .quad 0
    .long 1
    .byte 1, 1, 0, 1
    .quad 64
    .long 24
    .long 0
    .quad 0
    .long 2
    .byte 1, 0, 1, 0
    .quad 64
    .long 0
    .long 0
    .quad 0
.align 16
.Lbindings:
    .long 1
    .long 0
    .quad .Lsite_rootful
    .long 2
    .long 0
    .quad .Lsite_empty
.section .note.GNU-stack,"",@progbits
