# ad_tu_fword

RTL: `rtl/gpu/tu/ad_tu_fword.v`.  Parent: ad_tu_filter (one per lane).

## 1. Purpose and place

A lane's four result words of the 8-bit path (combinational).  Children: 4 × `ad_tu_frnd`.

## 3. Ports

`i_a` (160: the 4 channel sums), `i_lt` (128: the 4 texels), `i_vw` (32), `i_ctl` (19), `i_mk` / `o_res` (128).  6 ports.

## 4. Behaviour

As `ad_tu_filter.md` §4: outside the mask 0; texqlod (value[15:0] / 256, value[31:16] / 256, 0, 0); texsz (value, 0, 0, 0); gather of a depth format or a colour format; a depth texel (D, 0, 0, 1.0); else the four channels A / (255 × 2^32).  Each word is either a raw word or ad_tu_frnd of (p, sh, sign).

## 8. What the TB checks

Through `tb_ad_tu_filter`.  Formal (proven): masked lanes 0; texsz (value, 0, 0, 0); depth (D, 0, 0, 1.0) with D32F passed through; A = 0 → 0.0 and A = 255 × 2^32 → 1.0; texqlod of 0 → 0.  `MUT_TU_FWORD_NOMASK` fails it.

## 10. Status

v1 implemented.  Changes from the original: no RGB565, compare or swizzle words.
