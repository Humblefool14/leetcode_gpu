# ad_tu_wrap

RTL: `rtl/gpu/tu/ad_tu_wrap.v`.  Parent: ad_tu_foot (5 instances: i0, i1, j0, j1, k).  Model: `tumodel.wrap`.

## 1. Purpose and place

An integer texel index into a level by its address mode: {border, index} (combinational).

## 3. Ports

`i` (24, signed), `n` (16, ≥ 1), `mode` (2) / `w` (17).  4 ports.

## 4. Behaviour

Repeat i mod n; mirrored repeat m = i mod 2n, m < n ? m : 2n − 1 − m; clamp to edge clamp(i, 0, n − 1); clamp to border the same with the border bit when i < 0 or i ≥ n.  Precondition of the periodic modes: i ∈ [−9, p + 7] for the period p; then the modulo needs one correction for p ≥ 16 and a 5-bit remainder for p < 16 (no general divider).

## 7. Corner cases and errors

Outside the precondition the periodic result is unspecified; ad_tu_tcrd and ad_tu_foot guarantee it (proven).

## 8. What the TB checks

`tb_ad_tu_wrap` (20000 vectors).  Formal (`formal/ad_tu_wrap`, proven under the precondition): repeat — index < n and i − index a multiple of n; mirrored — index < n and index or 2n − 1 − index congruent to i modulo 2n; clamps exact.  `MUT_TU_WRAP_MIRROR` fails it.

## 10. Status

v1 implemented.
