# Jumps: backward JAL, long JAL offsets, JALR with an odd target, JALR with a
# base register that comes from the previous instructions (forwarding) or from a
# load, and JALR with rd = rs1.
# Link registers are stored as offsets from _start (see docs/instruction_tests.md).
.section .text
.globl _start
.equ SIGNATURE_BASE, 0x20000100

_start:
    li s0, SIGNATURE_BASE
    la s1, _start
    li s2, 0

    # Backward JAL: the block at back_target is before the jump.
    j forward
back_target:
    addi s2, s2, 1
    sub t1, t0, s1
    sw t1, 0(s0)
    sw s2, 4(s0)
    j after_back
forward:
    jal t0, back_target
    addi s2, s2, 100        # wrong path, must not execute
after_back:

    # JALR ignores bit 0 of the target. The PC must be even afterwards: auipc
    # shows it.
    la t0, odd_target
    jalr t1, 1(t0)
    addi s2, s2, 100
odd_target:
    auipc t2, 0
    sub t2, t2, s1
    sw t2, 8(s0)
    sub t1, t1, s1
    sw t1, 12(s0)

    # Base computed by the instruction just before JALR (forward from M).
    la t0, base_m
    addi t3, t0, 0
    jalr x0, 0(t3)
    addi s2, s2, 100
base_m:
    # ... two instructions before (forward from W) ...
    la t0, base_w
    addi t3, t0, -4
    nop
    jalr x0, 4(t3)
    addi s2, s2, 100
base_w:
    # ... and loaded just before (load-use stall).
    la t0, base_load
    la t4, pointer
    sw t0, 0(t4)
    lw t3, 0(t4)
    jalr x0, 0(t3)
    addi s2, s2, 100
base_load:

    # rd = rs1: the target uses the old value, rd gets the link.
    la t0, same_reg
    jalr t0, 0(t0)
    addi s2, s2, 100
same_reg:
    sub t0, t0, s1
    sw t0, 16(s0)

    # Link register used right after the jump.
    jal t5, link_now
link_now:
    sub t5, t5, s1
    sw t5, 20(s0)

    # Long forward and backward jumps (offset bits 11 and 12).
    jal t0, far_away
back_again:
    sw s2, 24(s0)
    j end_loop

end_loop:
    j end_loop

    .space 5000

far_away:
    addi s2, s2, 2
    jal x0, back_again

.section .data
.align 2
pointer:
    .word 0
