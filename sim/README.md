# Simulation module map (quick navigation)

This folder contains simulation-only VHDL wrappers and testbenches. These files
are compiled for GHDL/XSim but are not intended for synthesis.

If you want the higher-level story (pipeline stages, hazards, and BRAM timing),
start from [docs/microarchitecture.md](../docs/microarchitecture.md) and [docs/textbook_differences.md](../docs/textbook_differences.md).

## Full-core testbench (self-checking)

- `tb_minrv32.vhd` - Integration testbench used by `scripts/run_test.sh`:
  - Preloads instruction/data memories from `*.text.hex` / `*.data.hex` images.
  - Runs until the program reaches its final loop (a jump or branch to itself),
    then compares the DMEM signature window against a `.sig` file. Fails on a
    mismatch, or when the loop is not reached within `MAX_CYCLES`.
  - Prints the pipeline trace when `TRACE_ENABLE=true`
    (use `./scripts/run_test.sh --trace <name>`, see
    [Reading the pipeline trace](../docs/pipeline_trace.md)).
  - Treats missing input files as warnings by default; set `STRICT_FILES=true`
    to fail fast.

## Trace wrapper (simulation only)

- `top_trace.vhd` - Simulation-only wrapper around the synthesizable top:
  - Instantiates `rtl/top.vhd` unchanged, so every simulation runs exactly the
    design that Vivado synthesizes.
  - Reads internal signals (PC, instruction, control and hazard selections)
    with VHDL-2008 external names (`<<signal ...>>`) and brings them out as
    ports for the trace printer of the testbench. This works in GHDL and in
    XSim.
  - When a signal or an instance label in `rtl/` is renamed, change the
    matching external name here. The simulation stops with an error if a path
    no longer exists.

## Unit testbenches (component bring-up)

Under `unit/` you'll find small, assert-based testbenches for individual RTL
blocks:

- `unit/tb_alu.vhd` - ALU opcode coverage.
- `unit/tb_dmem.vhd` - byte lanes, read enable, and stores outside the memory.
- `unit/tb_hazard_unit.vhd` - forwarding and stall/flush behavior.
- `unit/tb_maindec.vhd` - all 131072 combinations of opcode, funct3 and funct7,
  including the unsupported ones.
- `unit/tb_mem_access_unit.vhd` - byte strobes and store alignment.
- `unit/tb_regfile.vhd` - x0 behavior and same-cycle bypass.

## Running

Use the scripts in `scripts/`:

- `./scripts/run_unit_tb.sh alu` - run a unit testbench (add `--fst/--vcd/--wave`).
- `./scripts/run_test.sh addi_only` - run an ISA test (add `--trace` to print the text trace).

For full script documentation (environment overrides, waveform options, batch
regression, etc.), see [docs/scripts.md](../docs/scripts.md).
