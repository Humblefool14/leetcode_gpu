#!/usr/bin/env bash
# run_formal.sh <block> [task...]
# Runs formal/<block>/<block>.sby: with SymbiYosys when it is installed (yowasp-sby, or sby on PATH),
# else with scripts/fv_run.py (the same .sby file run by plain yosys, yosys-abc and yosys-smtbmc).
# Prints one line per task: "FORMAL <block> <task> PASS|FAIL|ERROR|TIMEOUT".
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
cd "$HERE/../formal/$1"
if command -v yowasp-sby >/dev/null; then
  SBY="yowasp-sby --yosys yowasp-yosys --witness yowasp-yosys-witness --smtbmc yowasp-yosys-smtbmc --abc $HERE/../../ad_common/scripts/abc_compat.sh -f"
elif command -v sby >/dev/null; then
  SBY="sby --abc $HERE/../../ad_common/scripts/abc_compat.sh -f"
else
  SBY="python3 $HERE/../../ad_common/scripts/fv_run.py"
fi
blk=$1; shift
tasks=${*:-$(awk '/^\[tasks\]/{f=1;next} /^\[/{f=0} f&&NF{print $1}' "$blk.sby")}
rc=0
for t in $tasks; do
  $SBY "$blk.sby" $t > /dev/null 2>&1
  st=$(grep -o "DONE ([A-Z]*" "${blk}_$t/logfile.txt" 2>/dev/null | tail -1 | sed 's/DONE (//')
  # ABC finds a counterexample but the witness conversion may crash: report FAIL
  if [ "$st" != "PASS" ] && grep -q "returned FAIL" "${blk}_$t/logfile.txt" 2>/dev/null; then st=FAIL; fi
  fr=$(grep -o "BMC frames [0-9]* of [0-9]*" "${blk}_$t/logfile.txt" 2>/dev/null | tail -1)
  echo "FORMAL $blk $t ${st:-ERROR}${fr:+ ($fr)}"
  [ "$st" = "PASS" ] || rc=1
done
exit $rc
