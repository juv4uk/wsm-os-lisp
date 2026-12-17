# ===========================================================================
# nucleus-witness-gc-wire-certified-fixture.s
# #64 / #61: exact roots, register write-back, and stale-state reset.
# ===========================================================================
.extern wsm_gc_test_rewrite_mask
.extern wsm_gc_test_rewrite_rsi
.extern wsm_gc_test_rewrite_rdx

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

    # A: original result pair, later returned unchanged.
    movq %r12, %rdi
    movabsq $12, %rsi
    movabsq $20, %rdx
    call wsm_cons
.Lunmapped_a:
    movq %rax, 0(%rsp)
    movq %rax, .Lsaved_a(%rip)

    # B: only live at the mapped cons point in caller slot +8.
    movq %r12, %rdi
    movabsq $28, %rsi
    movabsq $36, %rdx
    call wsm_cons
.Lunmapped_b:
    movq %rax, 8(%rsp)

    # D: distinct existing heap Word used to falsify missing register write-back.
    movq %r12, %rdi
    movabsq $52, %rsi
    movabsq $60, %rdx
    call wsm_cons
.Lunmapped_d:
    movq %rax, wsm_gc_test_rewrite_rsi(%rip)

    movq 0(%rsp), %rsi
    movq $0, 0(%rsp)
    movq %r12, %rdi
    movabsq $44, %rdx
    movq $1, wsm_gc_test_rewrite_mask(%rip)
    call wsm_cons
.Lsite_cons:
    movq %rax, 32(%rsp)

    # The newly allocated cell must contain D, not the original A.
    movq %r12, %rdi
    movq 32(%rsp), %rsi
    call wsm_car
    cmpq wsm_gc_test_rewrite_rsi(%rip), %rax
    jne .Lbad
    movq %r12, %rdi
    movq %rax, %rsi
    call wsm_car
    cmpq $52, %rax
    jne .Lbad

    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $1, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_captures
    cmpq $1, %rax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_register_mask
    cmpl $1, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
    cmpl $1, %eax
    jne .Lbad
    leaq 8(%rsp), %rax
    movq %rax, 24(%rsp)
    movq %r12, %rdi
    xorl %esi, %esi
    call wsm_gc_safepoint_stack_root
    cmpq 24(%rsp), %rax
    jne .Lbad
    movq %r12, %rdi
    movq 8(%rsp), %rsi
    call wsm_car
    cmpq $28, %rax
    jne .Lbad
    movq $0, 8(%rsp)

    # E: next unmapped cons must clear mask/count/addresses left by the mapped cons.
    movq %r12, %rdi
    movabsq $64, %rsi
    movabsq $68, %rdx
    call wsm_cons
.Lunmapped_after_cons:
    movq %rax, wsm_gc_test_rewrite_rdx(%rip)
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax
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

    # Closure begins with A as env; hook replaces its saved %rdx with E.
    # %rsi=7 is definition_id and must remain unchanged.
    movq .Lsaved_a(%rip), %rdx
    movq $2, wsm_gc_test_rewrite_mask(%rip)
    movq %r12, %rdi
    movl $7, %esi
    call wsm_closure_new
.Lsite_closure:
    movq %rax, 40(%rsp)

    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $1, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_captures
    cmpq $2, %rax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_register_mask
    cmpl $2, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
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

    movq %r12, %rdi
    movq 40(%rsp), %rsi
    call wsm_closure_definition
    cmpl $7, %eax
    jne .Lbad
    movq %r12, %rdi
    movq 40(%rsp), %rsi
    call wsm_closure_environment
    cmpq wsm_gc_test_rewrite_rdx(%rip), %rax
    jne .Lbad
    movq %r12, %rdi
    movq %rax, %rsi
    call wsm_car
    cmpq $64, %rax
    jne .Lbad

    # Another unmapped allocator entry must clear the closure's %rdx root mask.
    movq %r12, %rdi
    movabsq $72, %rsi
    movabsq $76, %rdx
    call wsm_cons
.Lunmapped_after_closure:
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_register_mask
    testl %eax, %eax
    jnz .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
    testl %eax, %eax
    jnz .Lbad

    movq .Lsaved_a(%rip), %rax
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
    .long 8
    .long 0
    .quad 0
    .long 2
    .byte 2, 2, 0, 0
    .quad 64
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

.section .bss
.align 8
.Lsaved_a:
    .quad 0
.section .note.GNU-stack,"",@progbits
