# ===========================================================================
# wsm-os-lisp: minimal UEFI GOP framebuffer console (pure x86-64 assembly)
# ===========================================================================
#
# Why this exists: the freestanding kernel writes its witness transcript to
# COM1 only. The graduation board (GIGABYTE GA-H170-Gaming 3) has no rear
# DB-9 port, so a physical boot without a UART adapter would show a blank
# screen. This module mirrors every serial byte to the linear framebuffer
# handed off by bootloader 0.11.17, so the same transcript is visible on the
# monitor. Serial output stays authoritative: QEMU transcripts and parity
# gates are unaffected.
#
# BootInfo layout (bootloader_api =0.11.17, repr(C), measured):
#   BootInfo.framebuffer      @0x18   Optional<FrameBuffer>  size 64
#     .tag                    @0x18   u32: 0=Some, 1=None
#     .buffer_start (virtual) @0x20   u64
#     .info.byte_len          @0x28   u64
#     .info.width             @0x30   u64
#     .info.height            @0x38   u64
#     .info.pixel_format      @0x40   u32 (0=Rgb, 1=Bgr)
#     .info.bytes_per_pixel   @0x48   u64
#     .info.stride            @0x50   u64 (pixels per scanline)
#   BootInfo.physical_memory_offset @0x58  (cross-check: 0x18 + 64 = 0x58)
#
# buffer_start is a virtual address: src/bootloader-config.bin sets
# mappings.framebuffer = Dynamic and bootloader-x86_64-common 0.11.17
# passes mappings.framebuffer (a VirtAddr) into FrameBuffer::new.
#
# See docs/GOP-CONSOLE.md for the measurement and the limits of this witness.

.set CHAR_W, 16                  # 8x16 glyph, scaled 2x
.set CHAR_H, 32
.set FB_MARGIN, 16
.set FB_WHITE, 0x00FFFFFF

.section .data
.align 8
fb_base:        .quad 0
fb_pitch:       .quad 0          # bytes per scanline (stride * bpp)
fb_width:       .quad 0
fb_height:      .quad 0
fb_bpp:         .quad 0
fb_bytelen:     .quad 0
fb_cur_x:       .quad 0
fb_cur_y:       .quad 0
fb_ready:       .quad 0

.section .text

# ---------------------------------------------------------------------------
# fb_console_init: RDI = &BootInfo (may be null / framebuffer None)
# Fail-closed: any missing or implausible field leaves fb_ready = 0 and every
# later write becomes a no-op. Never faults the witness path.
# ---------------------------------------------------------------------------
.globl fb_console_init
fb_console_init:
    pushq %rbx
    pushq %rcx
    pushq %rdx
    pushq %rsi
    pushq %rdi

    testq %rdi, %rdi
    jz .Linit_out
    cmpl $0, 0x18(%rdi)              # Optional::Some tag
    jne .Linit_out

    movq 0x20(%rdi), %rax            # buffer_start (virtual)
    testq %rax, %rax
    jz .Linit_out
    movq %rax, fb_base(%rip)

    movq 0x48(%rdi), %rcx            # bytes_per_pixel
    cmpq $1, %rcx
    jb .Linit_out
    cmpq $4, %rcx
    ja .Linit_out
    movq %rcx, fb_bpp(%rip)

    movq 0x50(%rdi), %rax            # stride (pixels)
    testq %rax, %rax
    jz .Linit_out
    imulq %rcx, %rax
    movq %rax, fb_pitch(%rip)

    movq 0x30(%rdi), %rax            # width
    testq %rax, %rax
    jz .Linit_out
    cmpq $CHAR_W, %rax
    jb .Linit_out
    movq %rax, fb_width(%rip)

    movq 0x38(%rdi), %rax            # height
    testq %rax, %rax
    jz .Linit_out
    cmpq $CHAR_H, %rax
    jb .Linit_out
    movq %rax, fb_height(%rip)

    movq 0x28(%rdi), %rax            # byte_len
    movq %rax, fb_bytelen(%rip)

    # Clear what we own: min(byte_len, pitch*height).
    movq fb_pitch(%rip), %rcx
    imulq fb_height(%rip), %rcx
    testq %rax, %rax
    jz .Linit_cleared
    cmpq %rax, %rcx
    cmova %rax, %rcx
.Linit_cleared:
    movq fb_base(%rip), %rdi
    xorl %eax, %eax
    cld
    rep stosb

    movq $FB_MARGIN, fb_cur_x(%rip)
    movq $FB_MARGIN, fb_cur_y(%rip)
    movq $1, fb_ready(%rip)

.Linit_out:
    popq %rdi
    popq %rsi
    popq %rdx
    popq %rcx
    popq %rbx
    ret

# ---------------------------------------------------------------------------
# fb_put_pixel: RDI = x, RSI = y. Clobbers RAX, RCX. No-op on unsupported bpp.
# ---------------------------------------------------------------------------
fb_put_pixel:
    movq fb_pitch(%rip), %rax
    imulq %rsi, %rax
    movq fb_bpp(%rip), %rcx
    imulq %rdi, %rcx
    addq %rcx, %rax
    addq fb_base(%rip), %rax
    cmpq $4, fb_bpp(%rip)
    je .Lpx4
    cmpq $3, fb_bpp(%rip)
    je .Lpx3
    cmpq $2, fb_bpp(%rip)
    je .Lpx2
    cmpq $1, fb_bpp(%rip)
    je .Lpx1
    ret
.Lpx4:
    movl $FB_WHITE, (%rax)
    ret
.Lpx3:
    movb $0xFF, (%rax)
    movb $0xFF, 1(%rax)
    movb $0xFF, 2(%rax)
    ret
.Lpx2:
    movw $0xFFFF, (%rax)
    ret
.Lpx1:
    movb $0xFF, (%rax)
    ret

# ---------------------------------------------------------------------------
# fb_console_putc: EDI = character. Preserves all general-purpose registers.
# ---------------------------------------------------------------------------
.globl fb_console_putc
fb_console_putc:
    pushq %rbx
    pushq %rcx
    pushq %rdx
    pushq %rsi
    pushq %rdi
    pushq %r8
    pushq %r9
    pushq %r10
    pushq %r11
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    cmpq $0, fb_ready(%rip)
    je .Lputc_out

    movl %edi, %ebx
    cmpl $10, %ebx                   # '\n'
    je .Lputc_nl
    cmpl $13, %ebx                   # '\r'
    je .Lputc_cr
    cmpl $32, %ebx
    jb .Lputc_space
    cmpl $126, %ebx
    ja .Lputc_space
    jmp .Lputc_draw
.Lputc_space:
    movl $32, %ebx

.Lputc_draw:
    leaq wsm_fb_font8x16(%rip), %r12
    movl %ebx, %eax
    subl $32, %eax
    shlq $4, %rax
    addq %rax, %r12                  # glyph = font + (c-32)*16

    xorl %r13d, %r13d                # row 0..15
.Lputc_row:
    movzbl (%r12,%r13), %r14d        # bitmap row, MSB = leftmost
    xorl %r15d, %r15d                # bit 0..7
.Lputc_bit:
    movl $0x80, %eax                 # MSB = leftmost pixel
    movl %r15d, %ecx
    shrl %cl, %eax
    testl %eax, %r14d
    jz .Lputc_next_bit

    movq fb_cur_x(%rip), %rdi
    leaq (%rdi,%r15,2), %rdi
    movq fb_cur_y(%rip), %rsi
    leaq (%rsi,%r13,2), %rsi
    call fb_put_pixel                # (x,   y)
    leaq 1(%rdi), %rdi
    call fb_put_pixel                # (x+1, y)
    leaq 1(%rsi), %rsi
    call fb_put_pixel                # (x+1, y+1)
    decq %rdi
    call fb_put_pixel                # (x,   y+1)

.Lputc_next_bit:
    incl %r15d
    cmpl $8, %r15d
    jb .Lputc_bit
    incl %r13d
    cmpl $16, %r13d
    jb .Lputc_row

    addq $CHAR_W, fb_cur_x(%rip)
    jmp .Lputc_advance

.Lputc_nl:
    movq $FB_MARGIN, fb_cur_x(%rip)
    addq $CHAR_H, fb_cur_y(%rip)
    jmp .Lputc_advance

.Lputc_cr:
    movq $0, fb_cur_x(%rip)
    jmp .Lputc_out

.Lputc_advance:
    movq fb_cur_x(%rip), %rax
    addq $CHAR_W, %rax
    cmpq fb_width(%rip), %rax
    jbe .Lputc_vcheck
    movq $FB_MARGIN, fb_cur_x(%rip)
    addq $CHAR_H, fb_cur_y(%rip)

.Lputc_vcheck:
    movq fb_cur_y(%rip), %rax
    addq $CHAR_H, %rax
    cmpq fb_height(%rip), %rax
    jbe .Lputc_out
    movq $0, fb_cur_y(%rip)          # wrap instead of scroll (bounded witness)

.Lputc_out:
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %r11
    popq %r10
    popq %r9
    popq %r8
    popq %rdi
    popq %rsi
    popq %rdx
    popq %rcx
    popq %rbx
    ret

# RSI = buffer, EDX = length (mirror of the serial_write contract)
.globl fb_console_write
fb_console_write:
    pushq %rbx
    pushq %r12
    movq %rsi, %rbx
    movl %edx, %r12d
.Lwrite_loop:
    testl %r12d, %r12d
    jz .Lwrite_done
    movzbl (%rbx), %edi
    call fb_console_putc
    incq %rbx
    decl %r12d
    jmp .Lwrite_loop
.Lwrite_done:
    popq %r12
    popq %rbx
    ret

.include "fb_font8x16.inc"
