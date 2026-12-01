#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# clean.sh - Remove generated build/simulation artifacts from the repository.
#
# Usage:
#   ./scripts/clean.sh
#
# Removes:
# - build/                 (all script outputs, including waveforms and GHDL workdirs)
# - scripts/__pycache__/
# - work-obj*.cf           (GHDL work library index files created in repo root)
# - e~*                    (GHDL elaboration executables created in repo root)
# - .Xil/                  (Vivado temp/cache directory created in repo root)
# - vivado*.jou, vivado*.log, vivado_pid*.str
#                          (Vivado journal, log and crash files)
#
# Nothing else is touched. In particular tmp/ is kept: it is ignored by git, so
# personal files in it could not be recovered.
# -----------------------------------------------------------------------------

usage() {
  cat <<'EOF' >&2
Usage: ./scripts/clean.sh

Deletes build outputs and simulator artifacts so you can start from a clean tree.
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

for arg in "$@"; do
  case "${arg}" in
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: ${arg}"
      ;;
  esac
done

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd -- "${SCRIPT_DIR}/.." && pwd)

# Fixed artifact paths to always remove.
ARTIFACTS=(
  "${REPO_ROOT}/build"
  "${REPO_ROOT}/scripts/__pycache__"
  "${REPO_ROOT}/.Xil"
)

# Dynamically discover GHDL work-library index files (work-obj*.cf) and
# elaboration executables (e~*) that may have been created in the repo root.
shopt -s nullglob
for cf in "${REPO_ROOT}"/work-obj*.cf; do
  ARTIFACTS+=("${cf}")
done
# Include GHDL elaboration executables (e.g., e~tb_minrv32).
for elab in "${REPO_ROOT}"/e~*; do
  ARTIFACTS+=("${elab}")
done
# Include the journal, log and crash files (vivado.jou, vivado.log, backup
# variants like vivado_<pid>.backup.jou, vivado_pid<pid>.str) that Vivado drops
# in the directory it was launched from. Match regular files with these exact
# extensions only, so that other names starting with "vivado" are safe.
for vjunk in "${REPO_ROOT}"/vivado*.jou "${REPO_ROOT}"/vivado*.log "${REPO_ROOT}"/vivado_pid*.str; do
  [[ -f "${vjunk}" ]] && ARTIFACTS+=("${vjunk}")
done
shopt -u nullglob

# Remove every collected artifact and report what was deleted.
removed_any=false

for target in "${ARTIFACTS[@]}"; do
  if [[ -e "${target}" ]]; then
    rm -rf -- "${target}"
    echo "Removed ${target}"
    removed_any=true
  fi
done

if [[ "${removed_any}" = false ]]; then
  echo "Nothing to clean."
fi
