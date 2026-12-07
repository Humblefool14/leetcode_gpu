# ad_tu_layer

RTL: `rtl/gpu/tu/ad_tu_layer.v`.  Parent: ad_tu_addr (one per lane).  Model: `tumodel.layer`.

## 1. Purpose and place

Vulkan's array layer clamp(RNE(f), 0, cnt − 1) (combinational).

## 3. Ports

`f` (32, fp32), `cnt` (16, 0 reads as 1) / `l` (16).  3 ports.

## 4. Behaviour

NaN, zeros, denormals and negative values give 0; k = 150 − e: 1 ≤ k ≤ 24 gives 1.f >> k rounded to nearest even; k > 24 gives 0; k ≤ 0 (≥ 2^23, +infinity) gives cnt − 1; then clamped to cnt − 1.

## 8. What the TB checks

`tb_ad_tu_layer` (20000 vectors, half-integers and quarter offsets).  Formal (`formal/ad_tu_layer`, proven for all inputs): equal to a reference rounding as (m + 2^(k−1) − 1 + bit k) >> k.  `MUT_TU_LAYER_TRUNC` fails it.

## 10. Status

v1 implemented.
