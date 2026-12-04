# ad_tu_frnd

RTL: `rtl/gpu/tu/ad_tu_frnd.v`.  Parent: ad_tu_fword (one per word).  Model: `tumodel.frnd`.

## 1. Purpose and place

fp32 of p × 2^−sh rounded to nearest even (combinational).  Child: `ad_lzc` (ad_common).

## 3. Ports

`i_p` (80), `i_sh` (7), `i_neg` / `o_f` (32).  4 ports.

## 4. Behaviour

p = 0 gives +0.  n = msb(p); the 24 bits from the msb, rounded to nearest even on the guard and sticky bits; a carry out of the rounding raises the exponent; exponent n + 127 − sh.  The callers keep the result normal: A × 0x0101010101 (sh 72), b × 0x0101010101 (sh 40), c × (2^48 + 2^24 + 1) (sh 72), |v| (sh 8).

## 8. What the TB checks

Through `tb_ad_tu_filter` (every filtered channel, gather byte, D24 texel and texqlod value of the regression); the model's conversions are checked against plain floating point.  `MUT_TU_RNDTRUNC` fails `tb_ad_tu_filter`.  Formal (`formal/ad_tu_frnd`): exact below 2^24, the sign, +0 for 0, and monotone — together a faithful rounding (nearest and ties-to-even by simulation).  `MUT_TU_RND_EXP` fails it.

## 10. Status

v1 implemented.  Changes from the original: a general (p, sh, sign) interface instead of the source select `i_sel` and its per-source inputs (the select is in ad_tu_fword); combinational.
