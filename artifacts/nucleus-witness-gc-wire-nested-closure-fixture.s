# ===========================================================================
# nucleus-witness-gc-wire-nested-closure-fixture.s
# #61: a nested captured environment is reachable only through one exact root.
#
# Graph before the mapped safe point:
#   A = cons(sym1, sym2)
#   outer = closure(def=1, env=A)
#   inner = closure(def=2, env=outer)
#
# At the mapped closure allocation, inner exists only in %rdx. The stack
# copies and %rax are cleared; %rsi carries the scalar definition id 3.
# After allocation, accessors walk result -> inner -> outer -> A.
# This demonstrates object-edge reachability through closure environments,
# not an active tracing collector or reclamation.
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
    movl $1, %ecx
    call wsm_gc_wire_register

    # A is the original result pair (sym1 . sym2).
    movq %r12, %rdi
    movabsq $12, %rsi
    movabsq $20, %rdx
    call wsm_cons
.Lunmapped_a:
    movq %rax, 0(%rsp)
    xorq %rax, %rax
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax                   # this site has no map
    jne .Lbad

    # outer.env = A. There is deliberately no record for this allocator PC.
    movq 0(%rsp), %rdx
    movq $0, 0(%rsp)
    xorq %rax, %rax
    movq %r12, %rdi
    movl $1, %esi
    call wsm_closure_new
.Lunmapped_outer:
    movq %rax, 8(%rsp)
    xorq %rax, %rax
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax
    jne .Lbad

    # inner.env = outer. Retire the only stack copy before the call.
    movq 8(%rsp), %rdx
    movq $0, 8(%rsp)
    xorq %rax, %rax
    movq %r12, %rdi
    movl $2, %esi
    call wsm_closure_new
.Lunmapped_inner:
    movq %rax, 16(%rsp)
    movq $0, 8(%rsp)
    movq $0, 0(%rsp)
    xorq %rax, %rax
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $2, %eax                   # inner creation is also unmapped
    jne .Lbad

    # The one permitted live root is inner in %rdx. No heap Word remains in
    # the local frame or %rax; %rsi=3 is not a WSM Word.
    movq 16(%rsp), %rdx
    movq $0, 16(%rsp)
    xorq %rax, %rax
    movq %r12, %rdi
    movl $3, %esi
    call wsm_closure_new
.Lsite_nested_closure:
    movq %rax, 24(%rsp)

    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $1, %eax                   # CERTIFIED
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_register_mask
    cmpl $2, %eax                   # only %rdx contains a WSM root
    jne .Lbad
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
    testl %eax, %eax                # no stack roots at this site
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

    # result -> inner (definition 2)
    movq %r12, %rdi
    movq 24(%rsp), %rsi
    call wsm_closure_definition
    cmpl $3, %eax
    jne .Lbad
    movq %r12, %rdi
    movq 24(%rsp), %rsi
    call wsm_closure_environment
    movq %rax, 32(%rsp)
    movq %r12, %rdi
    movq 32(%rsp), %rsi
    call wsm_closure_definition
    cmpl $2, %eax
    jne .Lbad

    # inner -> outer (definition 1)
    movq %r12, %rdi
    movq 32(%rsp), %rsi
    call wsm_closure_environment
    movq %rax, 40(%rsp)
    movq %r12, %rdi
    movq 40(%rsp), %rsi
    call wsm_closure_definition
    cmpl $1, %eax
    jne .Lbad

    # outer -> A. Read both cons fields, then return A for the unchanged serial
    # result transcript. Every edge is crossed through its checked accessor.
    movq %r12, %rdi
    movq 40(%rsp), %rsi
    call wsm_closure_environment
    movq %rax, 48(%rsp)
    movq %r12, %rdi
    movq 48(%rsp), %rsi
    call wsm_car
    cmpq $12, %rax
    jne .Lbad
    movq %r12, %rdi
    movq 48(%rsp), %rsi
    call wsm_cdr
    cmpq $20, %rax
    jne .Lbad

    movq 48(%rsp), %rax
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
    .long 0x4752434D                # "GCRM"
    .short 1
    .short 1
    .long 32
    .long 0
    .quad .Lpc_base
    .quad 0
    .long 1
    .byte 2, 2, 0, 0                # closure allocator, %rdx only, no stack roots
    .quad 64
    .long 0
    .long 0
    .quad 0
.align 16
.Lbindings:
    .long 1
    .long 0
    .quad .Lsite_nested_closure
.section .note.GNU-stack,"",@progbits
