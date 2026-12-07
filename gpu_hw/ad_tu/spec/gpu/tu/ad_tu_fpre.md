# ad_tu_fpre

RTL: `rtl/gpu/tu/ad_tu_fpre.v`.  Parent: ad_tu_filter (one per lane).

## 1. Purpose and place

A lane's weights for the 8-bit path (combinational).

## 3. Ports

`i_wl` (32: {fw, fl, fv, fu}), `i_bil`, `i_p17`, `i_p18`, `i_one` / `o_w` (68: 4 × 17-bit texel weights), `o_wp` (17: the pass weight).  7 ports.

## 4. Behaviour

Bilinear: (256 − fu)(256 − fv), fu(256 − fv), (256 − fu)fv, fu fv; else 65536, 0, 0, 0.  W = 65536 for a single-pass quad, else (p17 ? fw : 256 − fw) × (p18 ? fl : 256 − fl).

## 8. What the TB checks

Through `tb_ad_tu_filter`.  Formal (proven): the weights sum to 65536; texel 0 takes all without bilinear or with zero fractions; W ≤ 65536, 65536 for a single pass.  `MUT_TU_FPRE_W3` fails it.

## 10. Status

v1 implemented.  Changes from the original: no compare (Dref conversions, order keys, VkCompareOp) and no LOD-query magnitudes (texqlod's values are converted in ad_tu_fword); combinational.
