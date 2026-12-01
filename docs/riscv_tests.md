# Official RISC-V tests

[riscv-tests](https://github.com/riscv-software-src/riscv-tests) is the test suite of the RISC-V project. Its `rv32ui` part has one program for each RV32I instruction. The programs are included as a git submodule in `third_party/riscv-tests` (a fixed version) and are run unchanged.

They complement the tests in `tests/isa/`: those are written for this core and checked against Spike, while these were written by others, and every program checks its own results.

## Running

```sh
git submodule update --init third_party/riscv-tests   # once, after cloning
./scripts/run_riscv_tests.sh                          # all tests
./scripts/run_riscv_tests.sh add lw jalr              # only some tests
FORWARDING_ENABLE=false ./scripts/run_riscv_tests.sh  # stall-only mode
```

Expected result, in both hazard modes:

```
Results: 40 passed, 2 expected failures, 0 failed out of 42 tests.
```

The output of each test is in `build/riscv-tests/<name>.log`.

## The two tests that do not pass

Both test features that MinRV32 does not have by design. The script runs them as well and reports them as `XFAIL` (expected failure) with the reason. If one of them passes one day, the script reports an error, so that the list stays correct.

| Test | What it needs | Why MinRV32 does not have it |
| --- | --- | --- |
| `fence_i` | Self-modifying code: it copies instructions into data memory, executes `FENCE.I`, and jumps to them. | `FENCE.I` is not part of RV32I; it belongs to the Zifencei extension. The core has separate instruction and data memories: instructions are fetched only from IMEM, and stores write only DMEM, so a program cannot execute code that it has written. A jump to a DMEM address fetches a word of IMEM instead. |
| `ma_data` | Loads and stores of halfwords and words at misaligned addresses, such as `lw` from `0x2000_0201`. | The RISC-V ISA does not require hardware support for misaligned accesses: an implementation may trap and let software emulate the access. MinRV32 has no traps, and it ignores the low address bits instead. The very first access of the test already shows this. Supporting it in hardware would need two memory accesses for one instruction. GCC does not generate misaligned accesses for normal C code. |

Neither affects the supported subset that is listed in the [README](../README.md#scope-rv32i-subset).

## How the programs run on MinRV32

Each program includes `riscv_test.h`, which defines how it starts and how it reports its result. The versions that come with riscv-tests use CSRs and traps. `tests/riscv-tests/riscv_test.h` replaces them:

| Step | What happens |
| --- | --- |
| Start | `_start` is in `.init`, which `link.ld` places at address `0x0`. |
| Pass | The program stores `0x600d` in the first word of the signature window (`0x2000_0100`). |
| Fail | It stores the number of the failing test case there instead. |
| End | Both end in a jump to itself, where the testbench compares the window with `tests/riscv-tests/pass.sig`. |

When a test fails, the log shows the number of the test case, for example `expected 0000600D got 00000005` for case 5. The cases are numbered in the test source, `third_party/riscv-tests/isa/rv32ui/<name>.S` or the `rv64ui` file that it includes.

---

[<- Back to documentation overview](../README.md#documentation-at-a-glance)
