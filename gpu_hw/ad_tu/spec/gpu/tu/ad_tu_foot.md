# ad_tu_foot

RTL: `rtl/gpu/tu/ad_tu_foot.v`.  Parent: ad_tu_addr (stage B, one per lane).  Model: `tumodel.foot`.

## 1. Purpose and place

One lane's footprint, weights and the four slots' byte addresses (combinational).  Children: 5 × `ad_tu_wrap`, 3 × `ad_tu_iclamp`, 4 × `ad_tu_toff`.

## 3. Ports

| Name | Dir | Width | Meaning |
| --- | --- | --- | --- |
| `op` | in | 2 | 0 texl, 1 texb, 2 texf, 3 texsz. |
| `gather` | in | 1 | Gather (the slice of a 3D image is nearest). |
| `is3d`, `tiled`, `lin` | in | 1 | 3D image; 4 × 4 tiles; bilinear (and linear in depth for 3D). |
| `ra` | in | 2 | Linear rows rounded up to 2^ra texels. |
| `p0` | in | 1 | The pass's second slice. |
| `mu`, `mv`, `mw` | in | 2 | Address modes. |
| `off` | in | 12 | Texel offsets {dw, dv, du}. |
| `x`, `y`, `z` | in | 32 | texf's integer coordinates (words 0, 1, 4). |
| `cu`, `cv`, `cw` | in | 31 | Texel coordinates, 8 fraction bits, signed. |
| `wl`, `hl`, `dl` | in | 16 | The level's sizes. |
| `lbase`, `plane` | in | 32 | Level base; the bytes of one slice. |
| `addr` | out | 128 | Slots 0-3: byte address. |
| `bord` | out | 4 | Slots 0-3: border texel. |
| `fuv` | out | 16 | {fv, fu}. |
| `fw` | out | 8 | The slice weight (3D linear), else 0. |

## 4. Behaviour

Nearest i = (cu >> 8) + du (j, v alike), the four slots texel (i, j).  Bilinear a = cu − 128, i0 = (a >> 8) + du, i1 = i0 + 1, fu = a & 255; texels 0-3 = (i0, j0), (i1, j0), (i0, j1), (i1, j1).  3D: slice nearest (cw >> 8) + dw, or (linear, not gather) ((cw − 128) >> 8) + dw + p0 with fw = the low 8 bits.  Each index through ad_tu_wrap by its mode.  texf: x + du, y + dv, z + dw clamped into the level (no wrap, no border).  Address = lbase + k × plane + ad_tu_toff(i, j); border = any index of the slot outside with clamp to border.

## 8. What the TB checks

`tb_ad_tu_foot` (20000 vectors through the model's coordinate path).  Formal (`formal/ad_tu_foot`, with coordinates in ad_tu_tcrd's proven ranges): every index given to ad_tu_wrap satisfies its precondition; border texels only with clamp to border and never for texf; nearest: four equal slots and zero weights; bilinear: the weights are the low bytes of (c − 128); fw only for 3D linear.  `MUT_TU_FOOT_NOHALF` fails it.

## 10. Status

v1 implemented.  Changes from the original: no cube (`face`, `stride`), multisample (`ms`, `smp`), block (`blk`, `psl`), 8/16-byte texel (`row`, `col`, `gwi`) inputs.
