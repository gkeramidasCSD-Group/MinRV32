# Branch conditions at their edges: every conditional branch with operands that
# are less, equal and greater, as signed and as unsigned numbers.
#
# Each branch adds one bit to s1: 1 = taken, 0 = not taken. The result of one
# operand pair is one signature word.
.section .text
.globl _start
.equ SIGNATURE_BASE, 0x20000100

.macro ONE op
    slli s1, s1, 1
    \op a0, a1, 1f
    j 2f
1:  ori s1, s1, 1
2:
.endm

.macro PAIR x, y, offset
    li a0, \x
    li a1, \y
    li s1, 0
    ONE beq
    ONE bne
    ONE blt
    ONE bge
    ONE bltu
    ONE bgeu
    sw s1, \offset(s0)
.endm

_start:
    li s0, SIGNATURE_BASE
    PAIR 5, 5, 0
    PAIR 4, 5, 4
    PAIR 6, 5, 8
    PAIR -1, 1, 12
    PAIR 1, -1, 16
    PAIR -1, -1, 20
    PAIR 0, 0, 24
    PAIR 0x80000000, 0x7fffffff, 28
    PAIR 0x7fffffff, 0x80000000, 32
    PAIR 0x80000000, 0x80000000, 36
    PAIR -5, -3, 40
    # Operands that differ in one bit only.
    PAIR 0x80000000, 0, 44
    PAIR 0, 0x80000000, 48
    PAIR 0x00010000, 0, 52
    PAIR 0x7ffffffe, 0x7fffffff, 56

end_loop:
    j end_loop
