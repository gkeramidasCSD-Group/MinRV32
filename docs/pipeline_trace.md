# Reading the pipeline trace

`--trace` prints what is in every pipeline stage, in every clock cycle:

```sh
./scripts/run_test.sh --trace pipeline_demo
FORWARDING_ENABLE=false ./scripts/run_test.sh --trace pipeline_demo   # stall-only mode
```

The trace comes from the testbench. `sim/top_trace.vhd` reads signals inside the unchanged RTL; nothing is added to the design. The same trace is available in Vivado's simulator (see [Vivado instructions](vivado_instructions.md#optional-pipeline-trace-output)).

## One block per clock cycle

A block is a snapshot of one clock cycle, for example:

```
CYCLE 3
FETCH: PC=0x0000000C
DECODE [lw x6, 0(x5)]: PC=0x00000008 INSTR=0x0002A303 ImmSrc=I
EXEC   [addi x5, x5, 256]: PC=0x00000004 SrcA=rs1 ALUSrc=imm ALUControl=add
MEM    [lui x5, 0x20000]
WB     [---]
HAZARD EXEC   [addi x5, x5, 256]: FwdA=M
```

- The lines `FETCH`, `DECODE`, `EXEC`, `MEM` and `WB` are the five stages in the **same** cycle, so **each line shows another instruction**. Read a block from bottom to top to see the instructions in program order: the oldest one is in `WB`.
- To follow **one** instruction, go from block to block: it moves down one line per cycle, unless it stalls.
- `[...]` is the instruction that is in the stage. `[---]` is a **bubble**: an empty slot that does nothing. Bubbles fill the pipeline after reset, and replace instructions that must wait or must not execute.
- The values are sampled at the clock edge that ends the cycle, when all signals have settled.

## The lines

| Line | Value | Meaning |
|---|---|---|
| `CYCLE` | number | Clock cycles since the end of reset. |
| `FETCH` | `PC` | The address that is being fetched (`PCF`). There is no instruction on this line: IMEM is a synchronous memory, so the instruction appears in Decode one cycle later. |
| `DECODE` | `PC`, `INSTR` | Address and encoding of the instruction in Decode. |
| | `ImmSrc` | Immediate format (`I S B U J`). Also printed for instructions without an immediate, where it has no effect. |
| | `BranchOp`, `Jump` | Printed for branches and jumps. |
| `EXEC` | `SrcA` | First ALU input: `rs1`, `pc`, or `zero` (for `lui`). |
| | `ALUSrc` | Second ALU input: `rs2` or `imm`. |
| | `ALUControl` | ALU operation. Branches show `sub`, as in the textbook, but the result is not used: `branch_unit` compares the operands. |
| | `Zero=taken` | The branch condition is true (`ZeroE`). The name comes from the textbook, where the ALU's zero flag decides the branch. |
| | `PCSrc=target` | The PC is redirected: taken branch, `jal`, or `jalr`. |
| `MEM` | `MemRead`, `MemWrite`, `MemSize`, `MemUnsigned`, `Addr`, `WriteData` | Printed for loads and stores. `WriteData` is the store value moved to its byte lanes. The data of a load is not known here; it appears in `WB` one cycle later. |
| `WB` | `RegWrite`, `ResultSrc`, `x5=...` | The register write: where the value comes from (`alu`, `mem`, `pc+4`), the register, and the value. A write to `x0` is ignored. |
| `HAZARD` | see below | One line for each decision of the hazard unit in this cycle. |

`TRACE: TotalCycles=N` is printed when the program reaches its final loop; `N` is the cycle in which the loop's jump is in Execute for the first time. A few more cycles follow, in which the last store reaches the memory.

## The `HAZARD` lines

The hazard unit makes three kinds of decisions. Each is about the instruction that the line names:

| Line | About | Meaning |
|---|---|---|
| `HAZARD EXEC ...: FwdA=M FwdB=W` | the instruction in **Execute** | Forwarding. `FwdA` is the `rs1` operand and `FwdB` the `rs2` operand; `M` or `W` is the stage that the value comes from. An operand that is not listed comes from the register file. |
| `HAZARD DECODE ...: StallF StallD FlushE` | the instruction in **Decode** | Data stall. An operand is not ready yet, so the instruction stays in Decode (`StallD`), the PC waits (`StallF`), and Execute receives a bubble (`FlushE`). |
| `HAZARD EXEC ...: FlushD FlushE` | the jump or taken branch in **Execute** | Control hazard. The instructions that are in Decode and in Fetch are on the wrong path; bubbles replace them. |

**`(unused)`.** The hazard unit compares register *fields* of the instruction words. An instruction that does not read `rs2` (or `rs1`) has immediate bits in that field, and they can look like a register number. `addi x6, x0, 5` has the value 5 in its `rs2` field, so after a write to `x5` the unit selects forwarding for operand B, although the ALU takes the immediate. The trace marks this as `FwdB=M(unused)`. It is harmless. In the same way a load-use stall can occur for a field that is not a register; it costs one cycle and does not change any result.

## Example: `pipeline_demo`

`tests/isa/pipeline_demo.S` shows every mechanism once:

```asm
0x00  lui  x5, 0x20000        li x5, 0x20000100 is two instructions
0x04  addi x5, x5, 256
0x08  lw   x6, 0(x5)
0x0C  addi x7, x6, 1          needs the load just before it
0x10  beq  x0, x0, 12         always taken, target 0x1C
0x14  addi x8, x0, 1          wrong path
0x18  addi x9, x0, 2          wrong path
0x1C  sw   x7, 0(x5)
0x20  jal  x0, 0              final loop
```

The table shows in which stage each instruction is (`F D E M W`). A repeated letter means that the instruction waits, and `x` that it is replaced by a bubble:

| Instruction | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `lui x5` | F | D | E | M | W | | | | | | | |
| `addi x5` | | F | D | E | M | W | | | | | | |
| `lw x6` | | | F | D | E | M | W | | | | | |
| `addi x7` | | | | F | D | D | E | M | W | | | |
| `beq` | | | | | F | F | D | E | M | W | | |
| `addi x8` (wrong path) | | | | | | | F | D | x | | | |
| `addi x9` (wrong path) | | | | | | | | F | x | | | |
| `sw x7` | | | | | | | | | F | D | E | M |
| `jal` | | | | | | | | | | F | D | E |

### Cycle 3: forwarding

```
CYCLE 3
FETCH: PC=0x0000000C
DECODE [lw x6, 0(x5)]: PC=0x00000008 INSTR=0x0002A303 ImmSrc=I
EXEC   [addi x5, x5, 256]: PC=0x00000004 SrcA=rs1 ALUSrc=imm ALUControl=add
MEM    [lui x5, 0x20000]
WB     [---]
HAZARD EXEC   [addi x5, x5, 256]: FwdA=M
```

`addi x5, x5, 256` is in Execute and needs `x5`. `lui x5` is one stage ahead, in Memory: its result exists but is not in the register file yet. `FwdA=M` takes it from there, so nothing has to wait.

### Cycles 4 to 6: load-use stall

```
CYCLE 4
FETCH: PC=0x00000010
DECODE [addi x7, x6, 1]: PC=0x0000000C INSTR=0x00130393 ImmSrc=I
EXEC   [lw x6, 0(x5)]: PC=0x00000008 SrcA=rs1 ALUSrc=imm ALUControl=add
MEM    [addi x5, x5, 256]
WB     [lui x5, 0x20000]: RegWrite=yes ResultSrc=alu x5=0x20000000
HAZARD EXEC   [lw x6, 0(x5)]: FwdA=M
HAZARD DECODE [addi x7, x6, 1]: StallF StallD FlushE (wait for an operand; a bubble enters EXEC)

CYCLE 5
FETCH: PC=0x00000010
DECODE [addi x7, x6, 1]: PC=0x0000000C INSTR=0x00130393 ImmSrc=I
EXEC   [---]
MEM    [lw x6, 0(x5)]: MemRead=yes MemSize=word Addr=0x20000100
WB     [addi x5, x5, 256]: RegWrite=yes ResultSrc=alu x5=0x20000100

CYCLE 6
FETCH: PC=0x00000014
DECODE [beq x0, x0, 12]: PC=0x00000010 INSTR=0x00000663 ImmSrc=B BranchOp=eq
EXEC   [addi x7, x6, 1]: PC=0x0000000C SrcA=rs1 ALUSrc=imm ALUControl=add
MEM    [---]
WB     [lw x6, 0(x5)]: RegWrite=yes ResultSrc=mem x6=0x00000000
HAZARD EXEC   [addi x7, x6, 1]: FwdA=W
```

In cycle 4, `addi x7, x6, 1` is in Decode and needs `x6`, which the load in Execute has not read yet. It cannot get the value in time: if it moved on, it would be in Execute in cycle 5, while the load is only presenting its address to the memory (`MEM` line), and the data arrives in Writeback in cycle 6. So it waits one cycle. In cycle 5 the PC and Decode are unchanged and Execute holds a bubble. In cycle 6 the load is in Writeback and `FwdA=W` delivers the loaded value.

### Cycles 7 to 10: taken branch

```
CYCLE 7
FETCH: PC=0x00000018
DECODE [addi x8, x0, 1]: PC=0x00000014 INSTR=0x00100413 ImmSrc=I
EXEC   [beq x0, x0, 12]: PC=0x00000010 SrcA=rs1 ALUSrc=rs2 ALUControl=sub Zero=taken PCSrc=target
MEM    [addi x7, x6, 1]
WB     [---]
HAZARD EXEC   [beq x0, x0, 12]: FlushD FlushE (taken; bubbles replace the instructions in DECODE and FETCH)

CYCLE 8
FETCH: PC=0x0000001C
DECODE [---]
EXEC   [---]
MEM    [beq x0, x0, 12]
WB     [addi x7, x6, 1]: RegWrite=yes ResultSrc=alu x7=0x00000001

CYCLE 9
FETCH: PC=0x00000020
DECODE [sw x7, 0(x5)]: PC=0x0000001C INSTR=0x0072A023 ImmSrc=S
EXEC   [---]
MEM    [---]
WB     [beq x0, x0, 12]

CYCLE 10
FETCH: PC=0x00000024
DECODE [jal x0, 0]: PC=0x00000020 INSTR=0x0000006F ImmSrc=J Jump=jal
EXEC   [sw x7, 0(x5)]: PC=0x0000001C SrcA=rs1 ALUSrc=imm ALUControl=add
MEM    [---]
WB     [---]
```

In cycle 7 the branch is in Execute and is taken. By then, two instructions behind it have been fetched: one is in Decode, and the other is being fetched. Both are on the wrong path. `FlushE` puts a bubble into Execute instead of the first one, and `FlushD` a bubble into Decode instead of the second one: both bubbles are visible in cycle 8, where the PC is already the branch target. The target reaches Execute in cycle 10, three cycles after the branch instead of one, so a taken branch or jump costs **two cycles**.

### Costs

| Situation | Extra cycles with forwarding | Extra cycles in stall-only mode |
|---|---|---|
| Result used by the next instruction (not a load) | 0 | 3 |
| Loaded value used by the next instruction | 1 | 3 |
| Taken branch, `jal`, `jalr` | 2 | 2 |
| Branch that is not taken | 0 | 0 |

With forwarding, `pipeline_demo` reaches its final loop in cycle 11; in stall-only mode in cycle 19.

---

[<- Back to documentation overview](../README.md#documentation-at-a-glance)
