#!/usr/bin/env bash
# mutations.sh : every ad_tu mutation must make its check fail (formal harness or simulation).
# A formal mutation runs the block's task with -D<MUT>; a simulation mutation rebuilds the testbench with
# +define+<MUT>.  Prints "MUT <block> <define>: caught | NOT caught"; exit 1 if any is not caught.
# MUT_ONLY=<regex> runs only the blocks / testbenches whose name matches.
cd "$(dirname "$0")/.." || exit 1
bad=0
fv() {  # block task define
  local b=$1 t=$2 d=$3 out
  [[ -n "${MUT_ONLY:-}" && ! "$b" =~ $MUT_ONLY ]] && return
  sed "s/read -formal /read -formal -D$d /" formal/$b/$b.sby > formal/$b/mut.sby
  out=$(cd formal/$b && timeout 1800 python3 ../../../ad_common/scripts/fv_run.py mut.sby "$t" 2>&1)
  rm -rf formal/$b/mut.sby formal/$b/mut_*
  if echo "$out" | grep -q "DONE (FAIL"; then echo "MUT $b $d: caught (formal $t)"
  else echo "MUT $b $d: NOT caught ($out)"; bad=1; fi
}
sv() {  # tb define [args]
  local tb=$1 d=$2; shift 2
  [[ -n "${MUT_ONLY:-}" && ! "$tb" =~ $MUT_ONLY ]] && return
  rm -rf build/vl/$tb
  if scripts/run_vl.sh "$tb" +define+$d "$@" > build/mut_$d.log 2>&1; then echo "MUT $tb $d: NOT caught"; bad=1
  else echo "MUT $tb $d: caught (simulation)"; fi
  rm -rf build/vl/$tb
}
fv ad_tu_fx32   prove MUT_TU_FX_NOSTICKY
fv ad_tu_unnorm prove MUT_TU_UNNORM_NOCLAMP
fv ad_tu_coord  prove MUT_TU_COORD_MOD24
fv ad_tu_layer  prove MUT_TU_LAYER_TRUNC
fv ad_tu_wrap   prove MUT_TU_WRAP_MIRROR
fv ad_tu_iclamp prove MUT_TU_ICLAMP_N
fv ad_tu_toff   prove MUT_TU_TILE_SWAP
fv ad_tu_plane  prove MUT_TU_PITCHOFF
fv ad_tu_lod    prove MUT_TU_LOD_NOSIZE
fv ad_tu_lsel   prove MUT_TU_LSEL_NOCLAMP
fv ad_tu_tcrd   prove MUT_TU_TCRD_SHIFT
fv ad_tu_foot   prove MUT_TU_FOOT_NOHALF
fv ad_tu_fpre   prove MUT_TU_FPRE_W3
fv ad_tu_fsum   prove MUT_TU_FSUM_NOACC
fv ad_tu_frnd   prove MUT_TU_RND_EXP
fv ad_tu_fword  prove MUT_TU_FWORD_NOMASK
fv ad_tu_mshr   prove MUT_MSHR_NOMERGE
fv ad_tu_desc   prove MUT_TU_DESC_NOREMARK
fv ad_tu_addr   prove MUT_TU_ADDR_FIRST
fv ad_tu_cache  prove_nodup MUT_TC_NOBYPASS
fv ad_tu_filter prove MUT_TU_FILT_PUSHALL
fv ad_tu        bmc   MUT_TU_BUSY_NOTR
sv tb_ad_tu_addr   MUT_TU_PITCHOFF
sv tb_ad_tu_filter MUT_TU_RNDTRUNC
exit $bad
