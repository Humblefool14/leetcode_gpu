# ad_tu_lsel

RTL: `rtl/gpu/tu/ad_tu_lsel.v`.  Parent: ad_tu_addr (stage A, one per lane).  Model: `tumodel.lsel`.

## 1. Purpose and place

A lane's λ', λ and the level it reads (combinational).  Child: `ad_tu_fx32`.

## 2. Parameters

None.

## 3. Ports

Inputs: `op` (2), `qlod`, `unn`, `gather`, `filt`, `miplin`, `mag_lin`, `min_lin`, `pas1`, `cw0` (32), `cw2` (32), `lam_q` (17, signed), `sbias` (13, signed 5.8), `minlod` (12), `maxlod` (12), `maxl` (4, LEVELS − 1).  Outputs: `lvl` (4), `lin`, `fl` (8), `lamp` (16, λ'), `dq` (16, texqlod's level).  21 ports.

## 4. Behaviour

- λ0: texl sat16(fx32(word 2, 8)); texb sat16(λq + sat16(fx32(word 2, 8))); texqlod λq; texf, texsz 0.
- λ' = sat16(λ0 + mipLodBias); λ = max(min(λ', maxLod), minLod) (minLod wins); unnormalized: λ' = λ = 0.
- Level: texsz min(word 0, 15) (unsigned); texf clamp(word 2, 0, maxl) (signed); gather 0 and bilinear; λ > 0: lin = MIN filter; mip linear: d = λ >> 8, d ≥ maxl → maxl (fl 0) else d + pas1 with fl = λ & 255; mip nearest min((λ + 127) >> 8, maxl); λ ≤ 0: level 0, lin = MAG filter.
- dq = clamp(λ, 0, maxl × 256).

## 5.-7.

Combinational; none beyond §4.

## 8. What the TB checks

`tb_ad_tu_lsel` (20000 vectors, every op and flag combination) against tumodel.

Formal (`formal/ad_tu_lsel`, proven): levels inside the image, texsz's level, texf's explicit level kept, gather level 0 bilinear, a second-level weight only with mip linear and inside the image, λ' = 0 unnormalized, dq clamped, linear filtering only where allowed.  `MUT_TU_LSEL_NOCLAMP` fails it.

## 10. Status

v1 implemented.  Changes from the original: no `ms` port (multisampling deferred); bias and LOD clamps passed at their field widths.
