# SB/SH into every lane, LB/LBU/LH/LHU from every lane, positive and negative.
.section .text
.globl _start
.equ SIGNATURE_BASE, 0x20000100

.macro LD op, off, sig
    \op t1, \off(s1)
    sw t1, \sig(s0)
.endm

_start:
    li s0, SIGNATURE_BASE
    la s1, data
    LD lb,  0, 0
    LD lb,  1, 4
    LD lb,  2, 8
    LD lb,  3, 12
    LD lbu, 0, 16
    LD lbu, 1, 20
    LD lbu, 2, 24
    LD lbu, 3, 28
    LD lh,  0, 32
    LD lh,  2, 36
    LD lhu, 0, 40
    LD lhu, 2, 44

    # Stores: the other lanes must keep their value. The source register has
    # other bits set above the stored ones.
    la s2, buf
    li t0, 0x99aabbcc
    sb t0, 0(s2)
    lw t1, 0(s2)
    sw t1, 48(s0)
    sb t0, 5(s2)
    lw t1, 4(s2)
    sw t1, 52(s0)
    sb t0, 10(s2)
    lw t1, 8(s2)
    sw t1, 56(s0)
    sb t0, 15(s2)
    lw t1, 12(s2)
    sw t1, 60(s0)
    sh t0, 16(s2)
    lw t1, 16(s2)
    sw t1, 64(s0)
    sh t0, 22(s2)
    lw t1, 20(s2)
    sw t1, 68(s0)

    # Negative offsets.
    lb t1, -1(s2)
    sw t1, 72(s0)
    sb t0, -2(s2)
    lw t1, -4(s2)
    sw t1, 76(s0)

end_loop:
    j end_loop

.section .data
.align 2
data:
    .byte 0x81, 0x7e, 0xfd, 0x03
before:
    .word 0x85112233
buf:
    .word 0x11111111, 0x11111111, 0x11111111, 0x11111111, 0x11111111, 0x11111111
