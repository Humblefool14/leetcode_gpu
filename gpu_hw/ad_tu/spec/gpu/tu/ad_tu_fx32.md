# ad_tu_fx32

RTL: `rtl/gpu/tu/ad_tu_fx32.v`.  Parents: ad_tu_lod, ad_tu_lsel, ad_tu_unnorm.  Model: `tumodel.fx32`.

## 1. Purpose and place

floor(f × 2^sh) of an fp32, saturated to a signed 32-bit integer (combinational).

## 3. Ports

`f` (32, fp32), `sh` (5) / `q` (32).  3 ports.

## 4. Behaviour

Zero, denormals and NaN give 0; infinities and k = e − 150 + sh ≥ 8 saturate (0x7FFFFFFF, 0x80000000 negative); else 1.f << k or >> −k with the sticky of the bits shifted out; negative values −(q + sticky).

## 8. What the TB checks

`tb_ad_tu_fx32` (20000 vectors).  Formal (`formal/ad_tu_fx32`, proven for all 2^37 inputs): equal to a 64-bit arithmetic-shift reference.  `MUT_TU_FX_NOSTICKY` fails it.

## 10. Status

v1 implemented.
