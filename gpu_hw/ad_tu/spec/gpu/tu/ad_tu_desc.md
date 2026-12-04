# ad_tu_desc

RTL: `rtl/gpu/tu/ad_tu_desc.v`.  Parent: ad_tu_addr.  Model: `tumodel.Desc`, `tumodel.level_offsets`.

## 1. Purpose and place

The TU's descriptors (STATE 0x090-0x18F: fragment slots 0-15; 0x200-0x2FF: vertex slots 16-31; 16 words a slot) and the byte offsets of their mip levels, computed in hardware from the image's size, level count, layout and view type.  Children: `ad_tu_plane` (one for the offset sum, one per read port), `rec_arbiter` (ad_common: the lowest marked slot).

## 2. Parameters

| Name | Default | Meaning |
| --- | --- | --- |
| `NSLOT` | `32` | Slots kept (formal: 2). |

## 3. Ports

| Name | Dir | Width | Meaning, handshake and timing |
| --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | Clock, synchronous reset (active low). |
| `st_we`, `st_idx`, `st_wdata` | in | 1, 10, 32 | STATE broadcast. |
| `busy` | out | 1 | A slot is marked or its offsets are being computed. |
| `rd_slot` | in | 5 | Read port: the slot (combinational); 16-31 the vertex stage's. |
| `rd_base`, `rd_size`, `rd_image`, `rd_stride`, `rd_samp`, `rd_lod` | out | 32 each | Words 0-5 of rd_slot. |
| `rd_row` | out | 2 | TEX_ROW[1:0] as it applies: 0 for tiled slots. |
| `rd_level` | in | 16 | Four level read ports (4 bits each, one per lane). |
| `rd_loff` | out | 128 | O_level of each port (0 for level 0 and levels above 12). |
| `rd_plane` | out | 128 | P_level of each port. |
| `fv_act`, `fv_cur`, `fv_lv`, `fv_mark` | out | 1, 5, 4, 32 | Formal-only (`-DAD_FV_DESC`): the computation's state. |

## 4. Behaviour

- Keeps words 0-5 (BASE, SIZE, IMAGE, LAYER_STRIDE, SAMPLER, LOD) and TEX_ROW[1:0] (word 7) of each slot; words 6 and 8-15 are not kept in v1.  Reset clears them and marks every slot.
- A write of SIZE, IMAGE or ROW marks the slot.  One slot at a time, the lowest marked first, levels 1-12 are computed one a cycle: O_0 = 0, O_{l+1} = O_l + P_l × D_l (32-bit wrap), P_l from ad_tu_plane (rows of w_l rounded up to 2^TEX_ROW for linear slots), D_l = max(1, count >> l) for view type 3D as written (IMAGE[11:9] = 2), 1 otherwise.  Kept as bits 31:6.
- A write to a slot while it is computed marks it again (it is computed once more).
- The read port is combinational; ad_tu_addr reads its quad's slot.

## 5. State machine

Idle →(a slot marked)→ computing levels 0..11 (12 cycles, the slot's mark cleared at the start) → idle.

## 6. Latency and throughput

12 cycles a marked slot (plus one to start); after reset 32 × 13 cycles.

## 7. Corner cases and errors

Writes outside the two ranges are ignored.  A quad waits while busy (ad_tu_addr's tx_ready).

## 8. What the TB checks

`tb_ad_tu_addr` / `tb_ad_tu` (the level offsets of every random descriptor through texel addresses, slots rewritten between batches, words written in random order, reserved words written).

Formal (`formal/ad_tu_desc`, NSLOT 2): `prove` — the read port returns the words last written to a solver-chosen slot; busy is low only when that slot's offsets were computed entirely after its last SIZE/IMAGE/ROW write (and after reset).  `bmc_offsets` — when idle, O_{L+1} = O_L + P_L for slots not 3D and O_0 = 0.  `MUT_TU_DESC_NOREMARK` fails `prove`.

## 9. References

`ad_tu_addr.md`, `ad_tu_plane.md`.

## 10. Status

v1 implemented.  Changes from the original: TEX_FORMAT (word 6, rd_fmt) is not kept; texel size is always 4 bytes (no block or 1-16 byte formats), so P_l has no compressed or byte-size cases; reset marks every slot (so offsets after reset are those of the zero descriptor rather than 0); four level read ports with their planes.
