# ad_tu_coord

RTL: `rtl/gpu/tu/ad_tu_coord.v`.  Parent: ad_tu_tcrd.  Model: `tumodel.coord`.

## 1. Purpose and place

A normalized texture coordinate with 24 fraction bits, before × size (combinational).

## 3. Ports

`f` (32, fp32), `mode` (2) / `c` (30, signed).  3 ports.

## 4. Behaviour

Repeat floor(f × 2^24) mod 2^24; mirrored repeat mod 2^25 (the fold is done on integer texels by ad_tu_wrap); clamp to edge and border floor(f × 2^24) clamped to [−16, 17] × 2^24.  Zero, denormals and NaN give 0.  Infinities need no special case: as huge finite values they give 0 for the periodic modes and the clamp's ends.  Negative values: −(q + sticky).

## 8. What the TB checks

`tb_ad_tu_coord` (20000 vectors).  Formal (`formal/ad_tu_coord`, proven for all 2^34 inputs): equal to a reference written another way (64-bit arithmetic shift, the modulo as low bits).  `MUT_TU_COORD_MOD24` fails it.

## 10. Status

v1 implemented (plain Verilog arithmetic instead of the am_* library).
