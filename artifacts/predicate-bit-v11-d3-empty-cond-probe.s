# Contract 12.0 D3:000 is structural empty, not a D1 predicate answer.
# Current-SENS exact-D1 COND lowering decodes each test through
# wsm_predicate_bit_bits before selecting or continuing a clause.
# Passing WSM NIL here must therefore raise the named Type condition.
.text
.globl wsm_entry
.type wsm_entry, @function
.extern wsm_predicate_bit_bits

wsm_entry:
    movq $1, %rsi                    # structural D3:000 ()
    call wsm_predicate_bit_bits
    movq $11, %rax                   # returning is a test failure
    ret
