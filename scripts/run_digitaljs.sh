#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# run_digitaljs.sh - Simulate the DigitalJS circuit of `top` without a browser.
#
# Usage:
#   ./scripts/run_digitaljs.sh [test-name ...]
#
# For every test (default: addi_only, lui_auipc, load_store) the script builds
# the program, generates build/digitaljs/<test>/top.digitaljs.json with the
# program loaded (gen_schematic.sh --digitaljs --mem-init), runs the circuit
# with the digitaljs engine, and compares the signature with tests/isa/<test>.sig.
# It uses the same circuit file that is uploaded to the DigitalJS web page.
#
# The engine is slow. Short assembly tests take seconds; C tests take minutes.
#
# Environment variables:
#   DJS_CYCLES : clock cycles to run (default: 150)
#   DJS_NODE_PATH : directory with the digitaljs npm module
#                   (default: the global npm directory)
#
# Requirements (in addition to those of gen_schematic.sh --digitaljs):
#   npm install -g digitaljs
# -----------------------------------------------------------------------------

usage() {
  cat <<'EOF' >&2
Usage: ./scripts/run_digitaljs.sh [test-name ...]

Simulates the DigitalJS circuit of the core for each test and compares the
signature with tests/isa/<test>.sig.
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  -*) usage; die "Unknown option: $1" ;;
esac

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd -- "${SCRIPT_DIR}/.." && pwd)
cd "${REPO_ROOT}"

tests=("$@")
[[ ${#tests[@]} -gt 0 ]] || tests=(addi_only lui_auipc load_store)
DJS_CYCLES=${DJS_CYCLES:-150}

command -v node >/dev/null 2>&1 || die "Missing required command: node"
export NODE_PATH="${DJS_NODE_PATH:-$(npm root -g 2>/dev/null || true)}"
# 3vl is a dependency of digitaljs and may be installed inside its directory.
NODE_PATH="${NODE_PATH}:${NODE_PATH}/digitaljs/node_modules"
node -e "require('digitaljs'); require('3vl')" >/dev/null 2>&1 \
  || die "Cannot import digitaljs - install with: npm install -g digitaljs"

passed=0
fail_list=()
for t in "${tests[@]}"; do
  echo "===> Simulating ${t} in DigitalJS"
  src=""
  for ext in S c; do
    if [[ -f "tests/isa/${t}.${ext}" ]]; then src="tests/isa/${t}.${ext}"; fi
  done
  [[ -n "${src}" && -f "tests/isa/${t}.sig" ]] || die "Test not found: ${t}"
  out="build/digitaljs/${t}"
  mkdir -p "${out}"
  ./scripts/build_prog.sh "${src}" "${t}" >/dev/null
  ./scripts/gen_schematic.sh -o "${out}" --digitaljs \
    --mem-init "imem_dp=build/${t}.text.hex" --mem-init "dmem=build/${t}.data.hex" \
    top > "${out}/gen.log" 2>&1 || { cat "${out}/gen.log"; fail_list+=("${t}"); continue; }
  awk 'NF { print tolower($1) }' "tests/isa/${t}.sig" > "${out}/expected.sig"
  words=$(wc -l < "${out}/expected.sig")
  if node scripts/digitaljs_sim.js "${out}/top.digitaljs.json" "${DJS_CYCLES}" "${words}" \
       > "${out}/actual.sig" && diff "${out}/expected.sig" "${out}/actual.sig"; then
    echo "PASS: ${t}"
    passed=$((passed + 1))
  else
    echo "FAIL: ${t}" >&2
    fail_list+=("${t}")
  fi
done

echo ""
echo "Results: ${passed} passed, ${#fail_list[@]} failed out of ${#tests[@]} DigitalJS simulations."
[[ ${#fail_list[@]} -eq 0 ]]
