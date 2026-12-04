# ad_tu_tcrd

RTL: `rtl/gpu/tu/ad_tu_tcrd.v`.  Parent: ad_tu_addr (stage A, one per lane).

## 1. Purpose and place

A lane's texel coordinates with 8 fraction bits (combinational).  Children: 3 × `ad_tu_coord`, 2 × `ad_tu_unnorm`.

## 3. Ports

`cw0`, `cw1`, `cw4` (32), `mu`, `mv`, `mw` (2), `wl`, `hl`, `dl` (16), `is3d`, `unn` / `cu`, `cv`, `cw` (31, signed).  14 ports.

## 4. Behaviour

Normalized: (ad_tu_coord(x, mode) × size) >> 16, floor (an arithmetic shift of the signed product).  Unnormalized: ad_tu_unnorm(x).  cw only for 3D (else 0).

## 8. What the TB checks

`tb_ad_tu_tcrd` (20000 vectors) against tumodel.  Formal (`formal/ad_tu_tcrd`): the ranges ad_tu_wrap relies on — repeat 0 ≤ c < 256 size, mirrored repeat 0 ≤ c < 512 size, clamps −16..17 × 256 size; unnormalized = ad_tu_unnorm; w = 0 unless 3D (proven for power-of-two level sizes, where the product is a shift; other sizes by simulation).  `MUT_TU_TCRD_SHIFT` fails it.

## 10. Status

v1 implemented.  Changes from the original: no cube face coordinates (`fcs`, `fct`, `cube` ports; cubes deferred).
