#!/usr/bin/env bash
# regress.sh [--quick | --sim-only] : the whole ad_tu regression.  Writes build/regress.txt.
#   1. tumodel self-check
#   2. leaf vectors (gen_vectors.py) and the 12 leaf testbenches
#   3. block / top vectors (gen_tu_vectors.py) and tb_ad_tu_addr, tb_ad_tu_filter, tb_ad_tu_cache, tb_ad_tu
#      at 32- and 64-byte lines, a 512-byte cache, and memory errors (a second vector set)
#   4. every formal task of formal/*/ (FTIMEOUT seconds each, default 1800); --quick skips the bmc tasks
# Needs ../ad_common beside this directory.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build; out=build/regress.txt; : > $out; fail=0
quick=0; [ "${1:-}" = "--quick" ] && quick=1
simonly=0; [ "${1:-}" = "--sim-only" ] && simonly=1
log() { echo "$*" | tee -a $out; }
sim() {  # tb [verilator args...]
  local tb=$1; shift
  rm -rf "build/vl/$tb"
  if scripts/run_vl.sh "$tb" "$@" > "build/sim_$tb.log" 2>&1; then
    log "SIM $tb $* $(grep '^PASS' build/sim_$tb.log | head -1)"
  else log "SIM $tb $* FAIL"; fail=1; fi
}
python3 sim/model/tumodel.py > /dev/null && log "MODEL tumodel self-check PASS" || { log "MODEL FAIL"; fail=1; }
python3 sim/model/gen_vectors.py --n 20000 > /dev/null
for t in fx32 unnorm coord layer wrap iclamp toff plane lod lsel tcrd foot; do sim tb_ad_tu_$t; done
python3 sim/model/gen_tu_vectors.py --seed 1 | tee -a $out
sim tb_ad_tu_addr
sim tb_ad_tu_filter
sim tb_ad_tu_cache
sim tb_ad_tu_cache -GTC_BYTES=512
sim tb_ad_tu
sim tb_ad_tu -GLINE_BYTES=64 -GLINE_SHIFT=6
sim tb_ad_tu -GTC_BYTES=512
python3 sim/model/gen_tu_vectors.py --seed 7 --err | tee -a $out
sim tb_ad_tu_cache -GERR=1 -GTC_BYTES=512
sim tb_ad_tu -GERR=1 -GLINE_BYTES=64 -GLINE_SHIFT=6 -GTC_BYTES=1024
python3 sim/model/gen_tu_vectors.py --seed 1 > /dev/null          # leave the default vectors in place
if [ $simonly = 1 ]; then echo "--- PASS: $(grep -c 'PASS' $out)  FAIL: $(grep -c 'FAIL' $out)"; exit $fail; fi
for d in formal/*/; do b=$(basename "$d"); [ -f "$d/$b.sby" ] || continue
  for t in $(awk '/^\[tasks\]/{f=1;next}/^\[/{f=0}f&&NF' "$d/$b.sby"); do
    case $t in bmc*) [ $quick = 1 ] && { log "FORMAL $b $t SKIPPED (--quick)"; continue; };; esac
    t0=$(date +%s)
    r=$(timeout "${FTIMEOUT:-1800}" scripts/run_formal.sh "$b" "$t" 2>&1 | tail -1)
    [ -z "$r" ] && r="FORMAL $b $t TIMEOUT"
    log "$r ($(( $(date +%s) - t0 ))s)"
    case $r in *PASS) ;; *) fail=1;; esac
  done
done
echo "--- PASS: $(grep -c 'PASS' $out)  other: $(grep -vc 'PASS\|SKIPPED\|^gen_tu' $out)"
exit $fail
