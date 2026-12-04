#!/usr/bin/env bash
# run_vl.sh <tb_name> [extra verilator args]
# Builds sim/tb/<tb_name>.sv with Verilator (--binary --timing) together with every RTL file of ad_tu
# and the ad_common primitives it uses (sim/tb/ad_tu_files.f), runs it from the repo root and checks
# that the log ends in "PASS <dut>".  Exit status 1 on a FAIL line or no PASS line.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
tb=$1; shift || true
dut=${tb#tb_}
mkdir -p build/vl
files=$(grep -v '^\s*#' sim/tb/ad_tu_files.f | grep -v '^\s*$')
verilator --binary --timing -j 4 -O2 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY \
    -Wno-UNOPTFLAT -Wno-CASEINCOMPLETE -Wno-MULTIDRIVEN -Wno-SYMRSVDWORD -Wno-INITIALDLY \
    --top-module "$tb" -Mdir "build/vl/$tb" -o "V$tb" "$@" $files "sim/tb/$tb.sv" \
    > "build/vl/$tb.build.log" 2>&1 || { tail -30 "build/vl/$tb.build.log"; echo "FAIL $dut (build)"; exit 1; }
"build/vl/$tb/V$tb" ${PLUSARGS:-} | tee "build/vl/$tb.log"
if grep -q "^FAIL" "build/vl/$tb.log" || ! grep -q "^PASS $dut" "build/vl/$tb.log"; then exit 1; fi
