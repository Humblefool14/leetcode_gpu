# ad_tu_toff

RTL: `rtl/gpu/tu/ad_tu_toff.v`.  Parent: ad_tu_foot (one per slot).  Model: `tumodel.toff`.

## 1. Purpose and place

The byte offset of 4-byte texel (i, j) in a plane of width w (32-bit wrap; combinational).

## 3. Ports

`i`, `j`, `w` (16), `tl`, `ra` (2) / `off` (32).  6 ports.

## 4. Behaviour

Linear: (j × r + i) × 4, r = w rounded up to a multiple of 2^ra (17 bits: 65535 → 65536).  Tiled: ((j / 4) × ceil(w / 4) + i / 4) × 64 + ((j % 4) × 4 + i % 4) × 4.

## 8. What the TB checks

`tb_ad_tu_toff` (20000 vectors).  Formal (`formal/ad_tu_toff`): off(0, 0) = 0; linear off(i + 1, j) − off(i, j) = 4 and off(i, j + 1) − off(i, j) = 4r; tiled the low 6 bits, the column step 64 and the row-of-tiles step 64 ceil(w/4) — which fix the function by induction (the row steps proven for power-of-two pitches, where the product is a shift; general pitches by simulation).  `MUT_TU_TILE_SWAP` fails it.

## 10. Status

v1 implemented.  Changes from the original: 4-byte texels only (no `pl` texel size or `bk` compressed-block inputs).
