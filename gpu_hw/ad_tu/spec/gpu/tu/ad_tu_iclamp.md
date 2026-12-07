# ad_tu_iclamp

RTL: `rtl/gpu/tu/ad_tu_iclamp.v`.  Parents: ad_tu_foot (texf), ad_tu_addr (texf's layer).  Model: `tumodel.iclamp`.

## 1. Purpose and place

A signed integer clamped into [0, n − 1] (combinational).

## 3. Ports

`v` (33, signed), `n` (16, ≥ 1) / `c` (16).  3 ports.

## 8. What the TB checks

`tb_ad_tu_iclamp` (20000 vectors).  Formal (proven): equal to a signed-comparison clamp.  `MUT_TU_ICLAMP_N` fails it.

## 10. Status

v1 implemented.
