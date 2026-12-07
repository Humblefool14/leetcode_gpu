# ad_tu_plane

RTL: `rtl/gpu/tu/ad_tu_plane.v`.  Parent: ad_tu_desc (5 instances).  Model: `tumodel.plane`.

## 1. Purpose and place

P_l, the bytes of one plane of level l of an image of 4-byte texels, rounded up to a multiple of 64 (32-bit wrap; combinational).

## 3. Ports

`sz` (32), `tiled`, `ra` (2), `l` (4) / `plane` (32).  5 ports.

## 4. Behaviour

w_l = max(1, w >> l), h_l likewise (0 sizes read as 1); linear r_l × h_l × 4 with r_l = w_l rounded up to 2^ra; tiled ceil(w_l/4) × ceil(h_l/4) × 64; + 63, the low 6 bits cleared.

## 8. What the TB checks

`tb_ad_tu_plane` (20000 vectors), and through every texel address of `tb_ad_tu_addr`.  Formal (`formal/ad_tu_plane`): a multiple of 64; equal to the formula written another way (power-of-two sizes); 64 for 1 × 1.  `MUT_TU_PITCHOFF` (rows not rounded) fails the formal check and `tb_ad_tu_addr`.

## 10. Status

v1 implemented.  Changes from the original: no `blk` / `psl` (4-byte texels only).
