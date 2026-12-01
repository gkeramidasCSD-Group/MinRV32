# Pipeline hazards: forwarding from M and W on both operands, their priority,
# x0 as a source and as a destination, store and branch encodings whose rd field
# looks like a register, load-use stalls, and the link register after a stall.
.section .text
.globl _start
.equ SIGNATURE_BASE, 0x20000100

_start:
    li s0, SIGNATURE_BASE
    la s1, data
    la s2, _start

    # M before W, on both operands.
    li t0, 1
    li t0, 2
    add t1, t0, t0
    sw t1, 0(s0)

    # W on rs1 and M on rs2, then the other way round.
    li t0, 10
    li t1, 3
    sub t2, t0, t1
    sw t2, 4(s0)
    li t1, 3
    li t0, 10
    sub t2, t0, t1
    sw t2, 8(s0)

    # Regfile bypass: the producer is in W while the consumer is in D.
    li t0, 21
    nop
    nop
    add t1, t0, t0
    sw t1, 12(s0)

    # Write to x0 at distance 1, 2 and 3: x0 must still read as zero, as rs1
    # and as rs2.
    addi x0, s0, 77
    add t0, x0, x0
    sw t0, 16(s0)
    addi x0, s0, 77
    nop
    add t0, x0, x0
    sw t0, 20(s0)
    addi x0, s0, 77
    nop
    nop
    addi t0, x0, 5
    sw t0, 24(s0)
    addi x0, s0, 77
    nop
    nop
    sub t0, s0, x0
    sw t0, 28(s0)

    # Load into x0.
    lw x0, 0(s1)
    add t0, x0, x0
    sw t0, 32(s0)

    # The rd field of a store holds immediate bits. Offset 8 looks like rd = x8
    # (s0), offset 9 like x9 (s1), and so on; these must not be forwarded. The
    # consumer uses the register as rs1 and as rs2, at distance 1 and 2.
    li s3, 0x100
    li s4, 0x200
    sw s3, 20(s1)           # rd field 20 = s4
    add t0, x0, s4          # rs2 = s4
    sw t0, 36(s0)
    sw s3, 20(s1)
    add t0, s4, x0          # rs1 = s4
    sw t0, 40(s0)
    sw s3, 20(s1)
    nop
    add t0, x0, s4
    sw t0, 44(s0)
    sw s3, 20(s1)
    nop
    add t0, s4, x0
    sw t0, 48(s0)

    # The same for a branch that is not taken: offset 20 looks like rd = x20.
    bne x0, x0, skip1
    add t0, x0, s4
    nop
    nop
    nop
skip1:
    sw t0, 52(s0)

    # Load-use on rs1, rs2, both, and as a store operand.
    lw t0, 0(s1)
    addi t1, t0, 1
    sw t1, 56(s0)
    lw t0, 4(s1)
    sub t1, x0, t0
    sw t1, 60(s0)
    lw t0, 4(s1)
    add t1, t0, t0
    sw t1, 64(s0)
    lw t0, 4(s1)
    sw t0, 68(s0)
    la t2, pointer
    sw s1, 0(t2)
    lw t3, 0(t2)
    lw t4, 4(t3)
    sw t4, 72(s0)

    # Load-use into a branch.
    li t5, 1
    lw t0, 0(s1)
    beq t0, x0, skip2
    li t5, 2
skip2:
    sw t5, 76(s0)

    # A jump that stalls in Decode because of a load. Its link value (PC+4) must
    # wait with it.
    la t0, stalled_jump_target
    la t2, pointer
    sw t0, 0(t2)
    lw t0, 0(t2)
    jalr t1, 0(t0)
    nop
stalled_jump_target:
    sub t1, t1, s2
    sw t1, 80(s0)

    # An auipc right after a stalled instruction: its PC must be right.
    lw t0, 0(s1)
    addi t1, t0, 1
    auipc t2, 0
    sub t2, t2, s2
    sw t2, 84(s0)

    # Wrong-path instruction that reads the link register of the jump: in
    # stall-only mode it stalls while the jump redirects the PC.
    li t3, 7
    jal t1, jumped
    add t3, t1, t1
jumped:
    sw t3, 88(s0)

    # Wrong-path load and store after a taken branch.
    li t3, 9
    beq x0, x0, branched
    sw x0, 88(s0)
    lw t3, 0(s1)
branched:
    sw t3, 92(s0)

end_loop:
    j end_loop

.section .data
.align 2
data:
    .word 41, 1000, 0, 0, 0, 0, 0, 0
pointer:
    .word 0
