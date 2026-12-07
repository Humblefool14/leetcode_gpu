# ad_tu_lod

RTL: `rtl/gpu/tu/ad_tu_lod.v`.  Parent: ad_tu_addr (3 instances: u, v, w).  Model: `tumodel.lod_axis`.

## 1. Purpose and place

texb's level of detail along one axis of the quad (combinational).  Children: 3 × `ad_tu_fx32`, 2 × `ad_lzc` (ad_common).

## 2. Parameters

None.

## 3. Ports

| Name | Dir | Width | Meaning |
| --- | --- | --- | --- |
| `a` | in | 96 | The axis' coordinate of lanes 0-2 (fp32, lane 0 low). |
| `size` | in | 16 | Level 0's size along the axis (≥ 1). |
| `en` | in | 1 | The axis counts (w only for a 3D image). |
| `lam` | out | 17 | λ of the axis, signed, 8 fraction bits. |

## 4. Behaviour

A_k = floor(a_k × 2^16) (ad_tu_fx32), m = max(|A1 − A0|, |A2 − A0|), λ = L2(m) + L2(size) − 4096 with L2(x) = 256 × msb(x) + the 8 bits below the msb; −32768 when m = 0 or ¬en.  ad_tu_addr takes the largest of the three axes.

## 5.-7.

Combinational; no corner cases beyond §4.

## 8. What the TB checks

`tb_ad_tu_lod` (20000 vectors: near-neighbour lanes with differences 2^-16..2^4, specials, random) against tumodel; `tb_ad_tu_addr` (texb).

Formal (`formal/ad_tu_lod`, proven for all inputs): range −4096..8446 or −32768; −32768 for ¬en or equal lanes; swapping lanes 1 and 2 changes nothing; doubling the size adds exactly 256.  `MUT_TU_LOD_NOSIZE` fails it.

## 9. References

`ad_tu_addr.md`.

## 10. Status

v1 implemented.  Changes from the original: one axis per instance selected by wiring (no `ax` port), no cube projection inputs (cubes deferred); the three axes are computed in parallel in one cycle.
