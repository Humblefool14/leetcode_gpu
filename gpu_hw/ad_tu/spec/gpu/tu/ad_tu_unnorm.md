# ad_tu_unnorm

RTL: `rtl/gpu/tu/ad_tu_unnorm.v`.  Parent: ad_tu_tcrd.  Model: `tumodel.unnorm`.

## 1. Purpose and place

An unnormalized coordinate floor(f × 256) clamped to [−2^28, 2^28] (combinational).  Child: `ad_tu_fx32`.

## 3. Ports

`f` (32, fp32) / `c` (30, signed).  2 ports.

## 8. What the TB checks

`tb_ad_tu_unnorm` (20000 vectors).  Formal (`formal/ad_tu_unnorm`, proven): ad_tu_fx32 with sh 8, clamped; always inside the bounds.  `MUT_TU_UNNORM_NOCLAMP` fails it.

## 10. Status

v1 implemented.
