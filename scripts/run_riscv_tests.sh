#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# run_riscv_tests.sh - Run the official riscv-tests (rv32ui) on the core.
#
# Usage:
#   ./scripts/run_riscv_tests.sh [--verbose] [test-name ...]
#
# Runs the unmodified programs of third_party/riscv-tests/isa/rv32ui (a git
# submodule) with the MinRV32 environment in tests/riscv-tests/riscv_test.h, and
# checks that each of them reports a pass. Get the submodule with:
#   git submodule update --init third_party/riscv-tests
#
# Two tests are expected to fail, because they test features that MinRV32 does
# not have by design (see docs/riscv_tests.md). They are run as well, and
# reported as XFAIL. If one of them passes, that is an error, because the list
# below is then out of date.
#
# Outputs:
#   build/riscv-tests/<name>.log   build and simulation output of each test
#
# Environment variables:
#   FORWARDING_ENABLE : 'true' or 'false' (default: true)
#   MAX_CYCLES        : simulation cycle budget (default: 20000)
#   GHDL, GHDL_STD, RISCV_GCC, RISCV_OBJCOPY, PYTHON : as in the other scripts
# -----------------------------------------------------------------------------

usage() {
  cat <<'EOF' >&2
Usage: ./scripts/run_riscv_tests.sh [--verbose] [test-name ...]

Runs the official rv32ui tests (third_party/riscv-tests) on the core.
Without test names, all of them are run.
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

require_cmd() {
  command -v -- "$1" >/dev/null 2>&1 || die "Missing required command: $1"
}

# Tests that are expected to fail, with the reason.
declare -A XFAIL=(
  [fence_i]="self-modifying code: needs FENCE.I (Zifencei) and code that is executed from data memory"
  [ma_data]="misaligned loads and stores, which the core does not support"
)

VERBOSE=0
tests=()
for arg in "$@"; do
  case "${arg}" in
    -h|--help) usage; exit 0 ;;
    -v|--verbose) VERBOSE=1 ;;
    -*) usage; die "Unknown option: ${arg}" ;;
    *) tests+=("${arg}") ;;
  esac
done

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd -- "${SCRIPT_DIR}/.." && pwd)
cd "${REPO_ROOT}"

# shellcheck source=/dev/null
source "${SCRIPT_DIR}/vhdl_sources.sh"

SUITE=third_party/riscv-tests/isa
[[ -d "${SUITE}/rv32ui" ]] || die "riscv-tests not found. Run: git submodule update --init third_party/riscv-tests"

if [[ ${#tests[@]} -eq 0 ]]; then
  for f in "${SUITE}"/rv32ui/*.S; do
    tests+=("$(basename "${f}" .S)")
  done
fi

GHDL=${GHDL:-ghdl}
require_cmd "${GHDL}"
read -r -a GHDL_STD_ARGS <<<"${GHDL_STD:---std=08}"
FORWARDING_ENABLE=${FORWARDING_ENABLE:-true}
case "${FORWARDING_ENABLE}" in
  true|false) ;;
  *) die "FORWARDING_ENABLE must be 'true' or 'false' (got: ${FORWARDING_ENABLE})" ;;
esac
MAX_CYCLES=${MAX_CYCLES:-20000}

OUT="${REPO_ROOT}/build/riscv-tests"
WORKDIR="${REPO_ROOT}/build/ghdl/run_riscv_tests"
mkdir -p "${OUT}" "${WORKDIR}"

# Same flags as build_prog.sh, plus the include directories. zifencei is only
# needed to assemble fence_i; no other test uses it.
TEST_CFLAGS="-march=rv32i_zifencei -mabi=ilp32 -nostdlib -mcmodel=medlow"
TEST_CFLAGS+=" -Itests/riscv-tests -I${SUITE}/macros/scalar"

# Elaborate the testbench once; the programs are passed as generics.
(
  cd "${WORKDIR}"
  "${GHDL}" -i "${GHDL_STD_ARGS[@]}" --workdir="${WORKDIR}" \
    "${VHDL_RTL_SOURCES[@]}" "${VHDL_SIM_SOURCES[@]}"
  "${GHDL}" -m "${GHDL_STD_ARGS[@]}" --workdir="${WORKDIR}" tb_minrv32
)

# Build and simulate one test. Returns 0 (passed), 1 (failed) or 2 (not built).
run_one() {
  local name=$1 src="${SUITE}/rv32ui/$1.S" base="riscv-tests-$1"
  CFLAGS="${TEST_CFLAGS}" ./scripts/build_prog.sh "${src}" "${base}" || return 2
  (
    cd "${WORKDIR}"
    "${GHDL}" -r "${GHDL_STD_ARGS[@]}" --workdir="${WORKDIR}" tb_minrv32 \
      -gIMEM_INIT_FILE="${REPO_ROOT}/build/${base}.text.hex" \
      -gDMEM_INIT_FILE="${REPO_ROOT}/build/${base}.data.hex" \
      -gEXPECTED_FILE="${REPO_ROOT}/tests/riscv-tests/pass.sig" \
      -gSIGNATURE_WORDS=1 \
      -gSTRICT_FILES=true \
      -gMAX_CYCLES="${MAX_CYCLES}" \
      -gFORWARDING_ENABLE="${FORWARDING_ENABLE}" \
      --assert-level=error
  ) || return 1
}

passed=0
xfailed=0
fail_list=()

for name in "${tests[@]}"; do
  [[ -f "${SUITE}/rv32ui/${name}.S" ]] || die "Test not found: ${SUITE}/rv32ui/${name}.S"
  log="${OUT}/${name}.log"
  rc=0
  run_one "${name}" > "${log}" 2>&1 || rc=$?
  if [[ "${VERBOSE}" != 0 ]]; then cat "${log}"; fi
  if [[ ${rc} -eq 2 ]]; then
    echo "FAIL:  ${name} (does not build, see ${log})"
    fail_list+=("${name}")
  elif [[ ${rc} -eq 0 && -z "${XFAIL[${name}]:-}" ]]; then
    echo "PASS:  ${name}"
    passed=$((passed + 1))
  elif [[ ${rc} -eq 0 ]]; then
    echo "FAIL:  ${name} (expected to fail, but it passed: update XFAIL in $0)"
    fail_list+=("${name}")
  elif [[ -n "${XFAIL[${name}]:-}" ]]; then
    echo "XFAIL: ${name} - ${XFAIL[${name}]}"
    xfailed=$((xfailed + 1))
  else
    echo "FAIL:  ${name} (see ${log})"
    grep -E "mismatch|TEST FAILED" "${log}" || true
    fail_list+=("${name}")
  fi
done

echo ""
echo "Results: ${passed} passed, ${xfailed} expected failures, ${#fail_list[@]} failed out of ${#tests[@]} tests."
if [[ ${#fail_list[@]} -gt 0 ]]; then
  echo "Failed tests: ${fail_list[*]}" >&2
  exit 1
fi
