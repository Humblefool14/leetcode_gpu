# ad_tu_addr

RTL: `rtl/gpu/tu/ad_tu_addr.v`.  Parent: ad_tu.  Model: `tumodel.quad_addr`.

## 1. Purpose and place

TU addressing: per quad, the slot's descriptor, the level of detail (texl explicit, texb from the quad's coordinates + bias), the level and the passes of mip linear and 3D linear filtering, the layer (2D array), the slice (3D), wrap on integer texel coordinates after the texel offsets, clamp to border, the bilinear footprint, texel byte addresses (linear or 4×4 tiled, 4-byte texels), and the results of texsz and texqlod.

Children: `ad_tu_desc`, 3 × `ad_tu_lod` (u, v, w), and per lane (4 each) `ad_tu_lsel`, `ad_tu_tcrd`, `ad_tu_layer`, `ad_tu_iclamp` (texf's layer), `ad_tu_foot`.

## 2. Parameters

| Name | Default | Meaning |
| --- | --- | --- |
| `NSLOT` | `32` | Descriptor slots (passed to ad_tu_desc). |

## 3. Ports

| Name | Dir | Width | Meaning, handshake and timing |
| --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | Clock, synchronous reset (active low). |
| `st_we`, `st_idx`, `st_wdata` | in | 1, 10, 32 | STATE broadcast (to ad_tu_desc). |
| `desc_busy` | out | 1 | ad_tu_desc computes level offsets. |
| `busy` | out | 1 | A quad is inside (not IDLE). |
| `tx_*` | | | As ad_tu (§3); `tx_ready` = IDLE and not desc_busy. |
| `ta_valid` / `ta_ready` | out / in | 1 | One pass of a quad; held until taken. |
| `ta_addr` | out | 512 | 4 lanes × 4 slots × 32-bit byte address (nearest: four times texel 0; 0 for texsz and texqlod). |
| `ta_bord` | out | 16 | 4 lanes × 4 slots: the slot is a border texel. |
| `ta_wts` | out | 128 | 4 lanes × {fw [31:24], fl [23:16], fv [15:8], fu [7:0]}. |
| `ta_tag`, `ta_mask`, `ta_last` | out | 16, 4, 1 | The quad's. |
| `ta_ctl` | out | 19 | [0] bilinear (a masked lane is), [1] format bit (BGRA8 / D32F), [2] no fetch (texsz, texqlod), [3] texf, [4] a later pass follows, [5] not the first pass, [7:6] border class (0 transparent black, 1 opaque black, 2 opaque white), [8] depth format, [12:9] 0 (compare: deferred), [13] gather, [15:14] its component, [16] texqlod, [17] the pass's second slice, [18] the pass's second level. |
| `ta_value` | out | 128 | Per lane: texsz {h, w}, texsz.l the level count, texsz.d the layer count or 3D level depth; texqlod {λ'[15:0], the level [15:0]} (8 fraction bits); else 0. |

## 4. Behaviour

Bit for bit as `tumodel.quad_addr`:

- **Descriptor** (STATE 0x090 + 16s, vertex 0x200 + 16s): BASE, SIZE (w [15:0], h [31:16], 0 reads as 1), IMAGE ([3:0] levels, 0 as 1, above 13 as 13; [7:4] format 0 RGBA8, 1 BGRA8, 2 D24, 3 D32F, 4-15 as 0; [8] tiled; [11:9] view type 0 2D, 1 2D array, 2 3D, 3-7 as 2D; [31:16] count, 0 as 1), LAYER_STRIDE, SAMPLER (wrap u [1:0], v [3:2], w [5:4]; mag [6], min [7], mip [8] linear; [12:9] ignored; border colour [15:13]; unnormalized [16]; mipLodBias [31:19] signed 5.8), LOD (minLod [11:0], 15.996 − maxLod [23:12], unsigned 4.8), ROW (TEX_ROW [1:0]).  Level offsets O_l and planes P_l from ad_tu_desc.
- **Unnormalized** (SAMPLER[16]): view type 2D, λ' = λ = 0, no mip linear, repeat and mirrored repeat read as clamp to edge, coordinates floor(x × 256) clamped to ±2^28 (ad_tu_unnorm).
- **Quad mode**: filtering allowed unless a depth format (then mag, min, mip linear read 0); mip linear = allowed ∧ ¬gather ∧ ¬unnormalized ∧ SAMPLER[8].  No fetch for texsz and texqlod (one pass, no addresses).
- **λ** (ad_tu_lsel): texl sat(fx(lod, 8)); texb sat(λq + sat(fx(bias, 8))), λq = max over u, v (and w of a 3D image) of ad_tu_lod; texqlod λq; λ' = sat(λ0 + mipLodBias); λ = max(min(λ', maxLod), minLod).
- **Level**: texsz word 0 (≤ 15); texf word 2 clamped to [0, LEVELS − 1]; gather 0 (bilinear); λ > 0: MIN filter, mip linear d = λ >> 8 (d ≥ LEVELS − 1: the last level alone, else d and d + 1 with fl = λ & 255), mip nearest min((λ + 127) >> 8, LEVELS − 1); λ ≤ 0: level 0, MAG filter.  Level sizes max(1, size >> level); d_l for 3D only.
- **Texel coordinates** (ad_tu_tcrd): ad_tu_coord(x, mode) × size >> 16 (8 fraction bits).
- **Layer**: a 2D array: ad_tu_layer(word 4) (RNE, clamped); texf: word 4 as an integer clamped; else 0.  Level base = BASE + layer × LAYER_STRIDE + O_level.
- **Footprint and addresses** (ad_tu_foot): as `ad_tu_foot.md`.
- **Passes**: (slice, level) = (0,0); then (1,0) when a masked lane has fw ≠ 0; then (0,1) when one has fl ≠ 0; then (1,1) when one has fw ≠ 0 at the second level.  Queries take one pass.  ta_ctl[4] on a pass with a later one, [5] on all but the first, [17], [18] the pass's bits.

## 5. State machine

IDLE →(tx_valid ∧ ¬desc_busy)→ LA (all lanes: λ, level, sizes, coordinates, layer, level base; registered) → LB (all lanes: footprint, addresses, weights; registered on ta_*; the next pass decided) → OUT →(ta_ready)→ LA (next pass) or IDLE.

## 6. Latency and throughput

3 cycles a pass plus the wait for ta_ready; one quad at a time.

## 7. Corner cases and errors

- Masked lanes are computed like the others; the cache does not fetch them.
- texb's λq uses lanes 0-2 whatever the mask.
- STATE writes are made while the TU is idle (ad_cp_seq); a quad also waits while ad_tu_desc computes offsets.
- The integer wrap needs each index within 9 texels of the period: ad_tu_tcrd's ranges and offsets of −8..7 give it (proven: formal/ad_tu_tcrd, formal/ad_tu_foot).

## 8. What the TB checks

`sim/tb/tb_ad_tu_addr.sv` (`PASS ad_tu_addr`): every pass of the 2400 random quads (`sim/vec/addr_exp.txt`, about 3500 passes of 1, 2 and 4 per quad) — all ta_* fields — against `tumodel.quad_addr`, with STATE writes between batches, random gaps and ta_ready.  `-DMUT_TU_PITCHOFF` makes it fail.

Formal (`formal/ad_tu_addr`, NSLOT 2): the pass protocol — taken only in IDLE with the descriptors stable, a pass held until taken, 1 to 4 passes in the order above with ta_ctl[5] and the slice/level bits, the tag/mask/last of the quad, busy exactly while a quad is inside, the next pass within 2 cycles.  `MUT_TU_ADDR_FIRST` fails it.

## 9. References

design §2.3, §3.7; `ad_tu_desc.md`, `ad_tu_lsel.md`, `ad_tu_tcrd.md`, `ad_tu_foot.md`.

## 10. Status

v1 implemented.  Changes from the original specification: no cube maps (no CUBE/CWAIT states), no compare or depth-compare reference, no TEX_FORMAT (8/16-byte texels, blocks, row and column passes, swizzle, the fp32 path bit), no multisampling or RGB565; ta_ctl 19 bits; λq computed in one cycle by three parallel ad_tu_lod (the original took three); 3 cycles a pass (LA, LB, OUT) without overlapping the next quad.
