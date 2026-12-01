# A short program for reading the pipeline trace: forwarding, a load-use stall
# and a taken branch. docs/pipeline_trace.md explains its trace cycle by cycle.
.section .text
.globl _start

_start:
    li   x5, 0x20000100         # lui + addi: the addi needs the lui (forwarding)
    lw   x6, 0(x5)
    addi x7, x6, 1              # needs the load just before it (stall)
    beq  x0, x0, target         # always taken
    addi x8, x0, 1              # wrong path, must not execute
    addi x9, x0, 2              # wrong path, must not execute
target:
    sw   x7, 0(x5)
end_loop:
    j    end_loop
