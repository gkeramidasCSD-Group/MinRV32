# Pipelined Microarchitecture

## Overview

This repository implements a five-stage RV32I pipeline (F/D/E/M/W) based on the Harris & Harris reference design. Instructions overlap in flight; explicit pipeline registers separate stages and a hazard unit adds forwarding, stall, and flush control. Instruction and data memories use synchronous reads (BRAM-style), and their output registers serve as the F->D and M->W pipeline registers for `InstrD` and `ReadDataW` respectively -- no separate explicit registers are needed for those two signals.

The design is intentionally modular. A pipelined `controller_pipe` + `datapath_pipe` split keeps decode/control separate from datapath math. `datapath_pipe` itself is a **structural** architecture that instantiates five stage wrappers (`fetch_stage`, `decode_stage`, `execute_stage`, `memory_stage`, `writeback_stage`), each containing named entity instances for pipeline registers (`pipe_reg`), muxes, and functional units. This hierarchy gives Vivado's elaborated design view a navigable per-stage breakdown, while dedicated VHDL entities isolate register storage, ALU logic, branch comparison, memory alignment, and load extension.

## Block diagrams

These schematics are generated straight from the RTL with Yosys + netlistsvg via
[`scripts/gen_schematic.sh`](../scripts/gen_schematic.sh) (default *hierarchical*
mode, so every sub-module instance is a labelled box). They show the design at
four zoom levels, from the system boundary down to the Execute-stage internals.
Open an image and zoom for the port-level wiring; the committed PDF renders used
by the [manual](../latex/manual/main.pdf)
live in [`latex/common/figures/`](../latex/common/figures/) (`uarch_*.pdf`).

To regenerate, e.g. `./scripts/gen_schematic.sh -o build/schematics riscvpipe`.

### System (`top`)

The synthesis top wires the pipelined core (`rvpipe_inst`) to the dual-port
instruction memory (`imem_dp_inst`) and the data memory (`dmem_inst`).

![netlistsvg block schematic of top: core plus instruction and data memories](../latex/common/figures/uarch_system.svg)

### Core (`riscvpipe`)

`riscvpipe` binds the controller (`ctrl_inst`), the structural datapath
(`datapath_inst`), and the hazard unit (`hazard_inst`).

![netlistsvg block schematic of riscvpipe: controller, datapath, and hazard unit](../latex/common/figures/uarch_core.svg)

### Datapath stages (`datapath_pipe`)

`datapath_pipe` is purely structural: it instantiates the five per-stage
wrappers (`fetch_inst`, `decode_inst`, `execute_inst`, `memory_inst`,
`writeback_inst`) and wires the inter-stage signals between them.

![netlistsvg block schematic of datapath_pipe: the five pipeline stage wrappers](../latex/common/figures/uarch_stages.svg)

### Execute-stage internals (`execute_stage`)

Drilling into one stage shows the named functional units: the ALU (`alu_inst`),
the branch unit (`branch_inst`), the forwarding and operand-select muxes
(`mux_a_fwd`/`mux_b_fwd`, `mux_a_sel`/`mux_b_sel`), the D->E pipeline registers
(`de_*_reg`), and the branch-target adder.

![netlistsvg block schematic of execute_stage internals: ALU, branch unit, forwarding and operand muxes, D-to-E registers](../latex/common/figures/uarch_execute.svg)

## Module Map

### High-level flow

The blocks below map directly to RTL entities and stage registers:

- **Fetch (F)** - `PCF` register and next-PC mux select between `PC+4` and taken branch/jump targets (`PCSrcE`, `JalrE`). The instruction memory (`imem_dp`, port A) reads the instruction at `PCF`; its registered output appears one cycle later as `InstrD`.
- **Decode (D)** - `InstrD` comes from the IMEM BRAM output register (masked to NOP by `flush_d_hold` when a pipeline flush was requested on the previous cycle). `PCD`/`PCPlus4D` are explicit pipeline registers. `controller_pipe` decodes opcode/funct fields, `extend` produces `ImmExtD`, and the `regfile` reads RS1/RS2.
- **Execute (E)** - `RD1E/RD2E/ImmExtE/PCE` pipeline registers feed the ALU and branch unit. Forwarding muxes select between `RDxE`, `ALUResultM`, and `ResultW`. Branch compare produces `ZeroE`.
- **Memory (M)** - `ALUResultM` holds the effective address. `mem_access_unit` aligns the store payload and generates byte strobes for SB/SH/SW before driving the DMEM interface.
- **Writeback (W)** - `ReadDataW` comes from the DMEM BRAM output register (no explicit capture needed); the WB mux selects between ALU, memory, or `PCPlus4W` and writes the regfile on the rising edge (with a combinational bypass mux to resolve same-cycle W->D read-after-write).

### `riscvpipe`, `top`, and `fpga_top`
`riscvpipe.vhd` binds `controller_pipe`, `datapath_pipe`, and `hazard_unit` into the pipelined core. `top.vhd` wires the core to a dual-port instruction memory (`imem_dp`) and a data memory (`dmem`), and exposes textbook top-level ports (`clk`, `reset`, `WriteData`, `DataAdr`, `MemWrite`, `MemRead`, `MemWStrb`) so the VHDL testbench can observe memory traffic directly. `fpga_top.vhd` is a thin synthesis wrapper around `top` that exposes `clk`, `reset`, and a single 1-bit `led` activity indicator (driven by the MSB of a free-running blink counter XORed with an XOR reduction of every observation signal from `top`: the counter makes the LED blink visibly while the clock runs, and the XOR fold prevents synthesis from removing the datapath as dead code). It also makes the core clock from the board clock with an MMCM (the FPGA's clock generator block; by default 80 MHz on Basys3 and ZedBoard, see [Vivado instructions](vivado_instructions.md#changing-the-core-clock)). It is the Vivado synthesis top and keeps the FPGA pad ring at 3 IOs while leaving the observation nets accessible via ILA + `MARK_DEBUG`.

> **Important (outside `riscvpipe`, implemented in `top`):** A registered mux in
> `top` routes data-side loads that target addresses below `DMEM_BASE_ADDR` to
> the second read port of `imem_dp`. This enables `.rodata` constants placed in
> the text region to be accessed by load instructions. The mechanism is
> essential for the software/hardware interface: the linker script places
> `.rodata` alongside `.text` in IMEM, and the dual-port read path makes those
> constants available to the core's load instructions without duplicating
> memory. See [Memory map](memory_map.md) for the address layout.

### `controller_pipe`
`controller_pipe.vhd` performs decode in D and registers control into E/M/W. It emits:

- `ImmSrcD` for immediate decoding.
- E-stage controls (`ALUControlE`, `SrcASelE`, `ALUSrcBE`, `BranchOpE`, `JumpE/JalrE`, `PCSrcE`).
- M/W stage controls for memory access and write-back (`MemWriteM`, `MemReadM`, `MemSizeM`, `MemUnsignedM`, `RegWriteM`, `RegWriteW`, `ResultSrcW`, `MemSizeW`, `MemUnsignedW`).

`FlushE` inserts a bubble in the D->E control register on data stalls and taken branches.

### `datapath_pipe`
`datapath_pipe.vhd` is a **structural** architecture that instantiates five stage wrappers and wires the inter-stage signals between them. It contains no processes or inline logic; every functional element lives inside a named sub-entity, producing a clear per-stage hierarchy in Vivado's elaborated design:

- **`fetch_stage`** (`fetch_inst`): PC register (`pipe_reg`), PC+4 adder, next-PC muxes (`mux2` instances: `pc_branch_or_jalr_mux`, `pc_next_mux`), and BRAM read-enable generation.
- **`decode_stage`** (`decode_inst`): F->D `pipe_reg` instances (`fd_pc_reg`, `fd_pc_plus4_reg`), `flush_d_hold` process (NOP insertion mux), `regfile`, and `extend`.
- **`execute_stage`** (`execute_inst`): D->E `pipe_reg` instances (8 registers), forwarding `mux3` instances, ALU-B `mux2`, `alu`, `branch_unit`, and branch/jump target computation.
- **`memory_stage`** (`memory_inst`): E->M `pipe_reg` instances (4 registers) and `mem_access_unit`.
- **`writeback_stage`** (`writeback_inst`): M->W `pipe_reg` instances (3 registers), `load_extend_unit`, and WB result `mux3`.

A reusable **`pipe_reg`** entity (generic `WIDTH`, ports for `clk/rst/flush/stall/d/q`) implements all explicit pipeline registers. `InstrD` and `ReadDataW` remain sourced from the BRAM output registers as described below, so they do not have corresponding `pipe_reg` instances.

### `hazard_unit`
A hazard is a situation in which the next instruction cannot simply move on. A
pipeline can have three kinds:

| Kind | In this core |
| ---- | ------------ |
| Structural: two instructions need the same hardware in the same cycle | Cannot occur. Instruction fetch and data accesses have separate memory ports, and the register file has two read ports and one write port. |
| Data: an instruction needs a result that is not in the register file yet | Forwarding, or a stall when the value does not exist yet. |
| Control: the next instruction is not known until a branch or jump is resolved | The core fetches the instruction at `PC+4`, and flushes it when the branch or jump goes somewhere else. |

`hazard_unit.vhd` is combinational. It looks at the instructions in D, E, M and W
in the current cycle and decides what happens at the next clock edge:

| Output | Effect |
| ------ | ------ |
| `ForwardAE`, `ForwardBE` | select where the operands of the instruction in E come from |
| `StallF` | the PC keeps its value |
| `StallD` | the instruction in D stays there |
| `FlushD` | a bubble enters D, instead of the instruction in F |
| `FlushE` | a bubble enters E, instead of the instruction in D |

The `FORWARDING_ENABLE` generic selects, at elaboration time, one of two modes
(`if ... generate`). They differ in the forwarding selects and in the internal
stall condition `stallD_i`; the stall and flush outputs are derived from it in the
same way. To watch all of this in a running program, see
[Reading the pipeline trace](pipeline_trace.md).

#### Forwarding mode (`FORWARDING_ENABLE=true`)

**Operand forwarding (`ForwardAE`, `ForwardBE`).** Each operand mux picks its
source for the instruction in E:

| Select | Source | Asserted when |
| ------ | ------ | ------------- |
| `"00"` | register file (`RDxE`) | no match, or the source is `x0` (default) |
| `"10"` | `ALUResultM` (from M) | `RsxE = RdM` and `RegWriteM='1'` and `MemReadM='0'` and `RsxE /= x0` |
| `"01"` | `ResultW` (from W)    | `RsxE = RdW` and `RegWriteW='1'` and `RsxE /= x0` |

- **M before W.** When instructions in M and in W write the same register, the
  one in M is the newer one, so its value must win. The `if/elsif` order encodes
  this.
- **Loads in M.** `ALUResultM` of a load is the memory address, not the data.
  `MemReadM='0'` excludes it. The load-use stall already keeps a dependent
  instruction out of E while the load is in M, so this guard never decides; it
  makes the condition correct on its own, without relying on the stall.
- **Jumps in M.** `ALUResultM` of a `JAL`/`JALR` is the jump target, not the link
  address `PC+4`. No guard is needed: the two instructions behind a jump are
  flushed, so E holds a bubble while the jump is in M and in W. The first
  instruction that can read the link register gets it from the register file.
- **`RegWrite`.** Stores and branches have no `rd`, but immediate bits in that
  field. Without this condition, they could look like producers.
- **`RsxE /= x0`.** A write to `x0` is ignored, so its value must never be
  forwarded.

**Load-use stall.** A load presents its address to the data memory in M, and the
data comes out in W. The next instruction would be in E one cycle too early:

| Cycle | n | n+1 | n+2 |
| ----- | - | --- | --- |
| load | E | M | **W** (data here) |
| next instruction, without a stall | D | **E** (needed here) | M |
| next instruction, with the stall | D | D | **E** (forwarded from W) |

So it stays in D for one cycle, and E receives a bubble. The condition, for a load
in E (`ResultSrcEb0='1'`), is:

```
stallD_i = ResultSrcEb0='1'
           and ( (Rs1D=RdE and Rs1D/=x0) or (Rs2D=RdE and Rs2D/=x0) )
```

**Register fields that are not registers.** The unit compares the instruction bits
where `rs1` and `rs2` would be, also for instructions that do not have them
(`LUI`, `AUIPC`, `JAL`, and the `rs2` field of loads and immediate instructions).
Immediate bits there can match a register number by chance. This never gives a
wrong result: the operand muxes ignore a forwarded value that is not used, and a
load-use stall that was not needed only costs a cycle. The trace marks such a
forwarding select as `(unused)`.

#### Stall-only mode (`FORWARDING_ENABLE=false`)

`ForwardAE/ForwardBE` are tied to `"00"` (the ALU always reads the register file),
so every data hazard is resolved by waiting in D. `stallD_i` is the OR of the
load-use term, which is a subset here, and a generic RAW (read-after-write) term:

```
rawStallD_b = (Rs1D=RdE or Rs2D=RdE) and RegWriteE='1' and RdE/=x0
           or (Rs1D=RdM or Rs2D=RdM) and RegWriteM='1' and RdM/=x0
           or (Rs1D=RdW or Rs2D=RdW) and RegWriteW='1' and RdW/=x0
```

- An instruction that uses the result of the one before it waits three cycles: while
  the producer is in E, in M, and in W.
- **The W term** is not strictly necessary, because the register file bypass already
  delivers the value that W writes in the same cycle. It is kept so that this mode
  does not depend on the bypass, and costs one cycle per hazard.
- **`RegWriteE/M/W='1'`.** Stores and branches have immediate bits in the `rd` field.
- **`Rdx /= x0`.** A write to `x0` is ignored, for example by `jal x0, ...` (the `j`
  pseudo-instruction) and by `nop`, so nothing has to wait for it.

#### Stall and flush outputs (both modes)

```
StallF = stallD_i and not PCSrcE
StallD = stallD_i and not PCSrcE
FlushD = PCSrcE
FlushE = stallD_i or PCSrcE
```

- **Data stall.** `StallF` keeps the PC and `StallD` keeps the instruction in D. The
  instruction word is in the output register of the IMEM, which `imem_en` holds.
  `FlushE` is needed as well: without the bubble, the waiting instruction would
  enter E now, with an operand that is not ready, and once more when the stall ends.
  The instruction that is in E is not affected; it moves on to M.
- **Taken branch or jump.** When it resolves in E (`PCSrcE='1'`), the two younger
  instructions, in D and in F, are on the wrong path. At the next clock edge they
  would enter E and D, so those two stages receive bubbles: **`FlushE`** kills the
  instruction that is in D, and **`FlushD`** the one that is in F. The target is
  fetched in the next cycle, so a taken branch or jump costs two cycles.
- **How the bubbles are made.** `FlushE` clears the D->E registers; with all control
  signals at zero, nothing happens in the later stages. `FlushD` clears `PCD` and
  `PCPlus4D`, and the `flush_d_hold` register replaces the instruction word by a NOP
  in the next cycle, because the IMEM output register holds the wrong-path
  instruction by then.
- **`and not PCSrcE` on the stalls.** In stall-only mode, a `JAL`/`JALR` in E can ask
  for both a redirect and a data stall: it writes a register that the wrong-path
  instruction in D reads. The redirect must win, so both guards are **required**:
  - on `StallF`, because the PC would keep its value. One cycle later the jump has
    left E, so it would be lost, and the core would continue on the wrong path;
  - on `StallD`, because the wrong-path instruction would stay in D and execute.
    `FlushD` does not remove it: `imem_en` and `flush_d_hold`, which replace or mask
    the instruction word, act only when `StallD='0'`.

  In forwarding mode the two cannot coincide, because a stall needs a load in E and a
  redirect a branch or jump in E.

### Memory helpers (`mem_access_unit`, `load_extend_unit`)
`mem_access_unit.vhd` computes byte strobes and aligned store data for SB/SH/SW. `load_extend_unit.vhd` applies byte/half/word sign/zero extension in the writeback stage using `MemSizeW/MemUnsignedW`.

### `regfile`
`regfile.vhd` is a 2R/1W register file with rising-edge writeback and a combinational write-forwarding (bypass) mux at each read port. This resolves same-cycle W->D read-after-write without requiring a falling-edge write, keeping all sequential logic on a single clock edge, and its asynchronous reads map to distributed RAM on the FPGA (see [Textbook differences](textbook_differences.md) for rationale).

## Core Operation (Pipeline)

1. **Fetch (F)** - `PCF` selects `PC+4` or the E-stage target. `InstrF` is read from instruction memory (`imem_dp`, port A).
2. **Decode (D)** - `InstrD`/`PCD` are registered. The controller decodes control signals and the regfile reads RS1/RS2. `ImmExtD` is produced.
3. **Execute (E)** - Forwarding selects the correct operands. The ALU computes results and `branch_unit` evaluates the branch. `PCSrcE` decides the next PC and triggers `FlushD` when taken.
4. **Memory (M)** - Address and store data are registered; stores are issued with byte strobes. Load data is captured into `ReadDataW`.
5. **Writeback (W)** - The WB mux selects ALU, memory, or `PCPlus4W` and writes the regfile on the rising edge.

Stalls and flushes preserve correctness when dependencies or control hazards occur.

## Extending or Integrating the Core

- **New instructions** typically update `maindec/aludec` plus the pipeline control registers in `controller_pipe`.
- **Alternative memories** can replace `imem`/`dmem` as long as they honor the same interfaces. Synchronous BRAM wrappers require treating memory outputs as pipeline registers and adjusting timing.

---

[<- Back to documentation overview](../README.md#documentation-at-a-glance)
