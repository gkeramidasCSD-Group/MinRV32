// riscv_test.h - MinRV32 environment for the official riscv-tests.
//
// The test programs in third_party/riscv-tests/isa/ are used unchanged. Each of
// them includes "riscv_test.h", which tells it how to start and how to report
// its result. The environments that come with riscv-tests need CSRs and traps,
// which MinRV32 does not have, so this one is used instead:
//
//   - start:  _start is in .init, which link.ld places at address 0.
//   - pass:   0x600d goes to the signature window at 0x2000_0100.
//   - fail:   the number of the failing test case goes there instead.
//   - end:    both end in a jump to itself, where the testbench compares the
//             signature with tests/riscv-tests/pass.sig.

#ifndef MINRV32_RISCV_TEST_H
#define MINRV32_RISCV_TEST_H

// The 32-bit tests reuse the 64-bit sources and select the rv32ui variant with
// these two macros. `init` is a hook that the official environments call.
#define RVTEST_RV32U .macro init; .endm
#define RVTEST_RV64U .macro init; .endm

#define TESTNUM gp

#define RVTEST_CODE_BEGIN       \
        .section .init;         \
        .globl _start;          \
_start: j test_code;            \
        .text;                  \
test_code:                      \
        li TESTNUM, 0;

#define RVTEST_CODE_END         \
1:      j 1b;

#define RVTEST_PASS             \
        li t5, 0x20000100;      \
        li t6, 0x600d;          \
        sw t6, 0(t5);           \
1:      j 1b;

#define RVTEST_FAIL             \
        li t5, 0x20000100;      \
        sw TESTNUM, 0(t5);      \
1:      j 1b;

#define EXTRA_DATA
#define RVTEST_DATA_BEGIN .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END   .align 4; .global end_signature; end_signature:

#endif
