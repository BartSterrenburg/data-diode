#!/bin/bash
# Linux counterpart of run.ps1: run.sh simulation|hardware|software|program|diagnose|test
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd -P)
# Vitis fails on paths with spaces, so it builds in a workspace that links back here.
work=${DIODE_WORK:-$HOME/Tools/dd-build}
cd "$root"

server() {
 ss -ltn | grep -q ':3121 ' && return
 setsid hw_server -s tcp::3121 >/dev/null 2>&1 &
 for _ in $(seq 25); do ss -ltn | grep -q ':3121 ' && return; sleep 0.2; done
 echo "hw_server did not start" >&2; exit 1
}

case "${1:-test}" in
 simulation) vivado -mode batch -source scripts/simulate.tcl -log reports/simulation.log -journal reports/simulation.jou ;;
 hardware) vivado -mode batch -source scripts/build.tcl -log reports/vivado.log -journal reports/vivado.jou ;;
 software)
  mkdir -p "$work/build"
  for d in release software scripts; do ln -sfn "$root/$d" "$work/$d"; done
  (cd "$work" && DIODE_ROOT=$work PYTHONUNBUFFERED=1 vitis -s scripts/build_software.py) 2>&1 | tee reports/software_build.log
  grep -q '^SOFTWARE_BUILD_PASS$' reports/software_build.log ;;
 program) server; xsdb scripts/program.tcl 2>&1 | tee reports/program.log ;;
 diagnose) server; xsdb scripts/diagnose.tcl ;;
 test) python client.py --test ;;
 *) echo "usage: run.sh simulation|hardware|software|program|diagnose|test" >&2; exit 2 ;;
esac
