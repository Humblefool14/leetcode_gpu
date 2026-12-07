# ad_tu

RTL: `rtl/gpu/tu/ad_tu.v`.  Parent: ad_top (HAS_TU).  Model: `sim/model/tumodel.py` (`tu_quad`).

## 1. Purpose and place

The texture unit, v1: addressing, cache, filter; one AMB client.

Children: `ad_tu_addr` (with `ad_tu_desc`, 3 × `ad_tu_lod`, 4 × `ad_tu_lsel` / `ad_tu_tcrd` / `ad_tu_layer` / `ad_tu_foot`), `ad_tu_cache` (with `ad_tu_mshr`), `ad_tu_filter` (the 8-bit path, with `ad_tu_fpre`, `ad_tu_fsum`, `ad_tu_fword`, `ad_tu_frnd`).  Common primitives (ad_common): `ad_fifo`, `ad_ram_1r1w`, `rec_arbiter`, `ad_popcount`, `ad_lzc` (added for the TU).

```
 tx_* ──► ad_tu_addr ──ta_*──► ad_tu_cache ──tc_*──► ad_tu_filter ──► tr_*
           │ ad_tu_desc ◄── STATE        │ ad_tu_mshr ◄──► AMB req/rsp
```

## 2. Parameters

| Name | Default | Meaning |
| --- | --- | --- |
| `ADDR_W` | `32` | GPU address width. |
| `LINE_BYTES` | `32` | AMB line size: 32 or 64 (KC705). |
| `LINE_SHIFT` | `5` | log2(LINE_BYTES). |
| `TC_BYTES` | `8192` | Texture cache size (at least 8 lines: 2 sets of 4 ways). |
| `NMSHR` | `4` | Texture cache lines in flight. |
| `NSLOT` | `32` | Descriptor slots (16 fragment + 16 vertex; formal uses 2). |

## 3. Ports

Clock/reset domain: clk (gclk).  Resets are synchronous and active low.

| Name | Dir | Width | Meaning, handshake and timing |
| --- | --- | --- | --- |
| `clk` | in | 1 | Clock (gclk). |
| `rst_n` | in | 1 | Synchronous reset, active low. |
| **STATE broadcast (from ad_cp_state)** | | | |
| `st_we` | in | 1 | One-cycle write of STATE[st_idx]. |
| `st_idx` | in | 10 | STATE index (0x090-0x18F fragment slots, 0x200-0x2FF vertex slots). |
| `st_wdata` | in | 32 | STATE value; the block keeps the words of its range. |
| `inv` | in | 1 | INVALIDATE[1] (T$). |
| `busy` | out | 1 | STATUS.TU_BUSY. |
| **Requests from the SU (ad_su tx_*/tr_*)** | | | |
| `tx_valid` | in | 1 | Quad. |
| `tx_ready` | out | 1 | Taken. |
| `tx_op` | in | 8 | [1:0] 0 texl, 1 texb, 2 texf, 3 texsz; [2] .c form (ignored in v1); [3] gather (texl) or texsz.d; [5:4] gather's component; [6] query (texb: texqlod; texsz: texsz.l); [7] 0. |
| `tx_slot` | in | 4 | Slot. |
| `tx_vs` | in | 1 | The vertex stage's slots (16 + slot). |
| `tx_mask` | in | 4 | Lanes. |
| `tx_coord` | in | 640 | 4 lanes × {u (or x), v (or y), lod/bias/level, Dref (ignored in v1), the third coordinate (layer or w or z)} × 32 bits, lane 0 first. |
| `tx_off` | in | 12 | Texel offsets {dw, dv, du}, signed 4 bits each. |
| `tx_tag` | in | 16 | Tag. |
| `tx_last` | in | 1 | Last. |
| **Return** | | | |
| `tr_valid` | out | 1 | Returned quad (in request order). |
| `tr_ready` | in | 1 | Taken. |
| `tr_tag` | out | 16 | Tag. |
| `tr_data` | out | 512 | 4 lanes × RGBA fp32 (texsz: lane word 0 = {h, w}). |
| `tr_last` | out | 1 | Last. |
| **AMB client port (design §4.1)** | | | |
| `req_valid` / `req_ready` | out / in | 1 | Request; payload held until taken. |
| `req_write` | out | 1 | Always 0 (the TU only reads). |
| `req_line` | out | ADDR_W-LINE_SHIFT | Line address. |
| `req_be`, `req_wdata` | out | LINE_BYTES, LINE_BYTES*8 | 0. |
| `req_tag` | out | 8 | The MSHR entry. |
| `rsp_valid`, `rsp_write`, `rsp_tag`, `rsp_rdata`, `rsp_error` | in | 1, 1, 8, LINE_BYTES*8, 1 | Response, one cycle, no back-pressure, any order. |

## 4. Behaviour

Wiring.  Quads keep their order end to end: the address stage and the cache hold one pass at a time, the filter returns quads through a FIFO in the order their last passes arrive.  `busy` = tx_valid | the address stage not idle | ta_valid | the descriptors computing offsets | the cache (a pass, or a line in flight) | tc_valid | the filter not idle | tr_valid.  STATE writes of the TU range are made while `busy` is low (ad_cp_seq holds SET_REG while TU_BUSY).

Formats of v1 (TEX_IMAGE[7:4], the earlier codes): 0 RGBA8, 1 BGRA8, 2 D24, 3 D32F, 4-15 read as 0.  View types: 0 2D, 1 2D array, 2 3D; 3 (cube) and 4-7 read as 2D.

## 5. State machine

None (wiring).

## 6. Latency and throughput

A pass: 3 cycles in the address stage (LA, LB, OUT), in the cache 2 + one cycle per fetched slot scanned plus 1-2 per slot captured (hits), 1 cycle in the filter.  Bilinear quads with every lane: about 40 cycles a pass on hits; misses overlap up to NMSHR lines.  Mip linear and 3D linear filtering send a quad 2 or 4 times through the cache and filter.  Measured on the random regression: ~60 cycles a quad.

## 7. Corner cases and errors

An AMB error response gives the texels of that line 0 (the line is not installed).  Unused descriptor features read as in §4.

## 8. What the TB checks

`sim/tb/tb_ad_tu.sv`: every quad of `sim/vec/tu_in.txt` (2400 quads from `gen_tu_vectors.py`: random descriptors of every view type, format, layout, address mode, filter, LOD clamp, bias and border colour, every op and query, masks, offsets, unnormalized coordinates; STATE writes between batches, invalidates) through the whole TU on `ad_amb_rom` (random accept and latency, out-of-order responses): the tag, last and 16 words of every quad against `tumodel.tu_quad`.  Run with 32- and 64-byte lines, a 512-byte cache (evictions), and memory errors (`--err`, ERR = 1).  Prints `PASS ad_tu`.

Formal (`formal/ad_tu`, bmc 12): quads leave in order (each tag = its number), busy while any quad is out, reads only, requests held until taken (`ad_amb_client_props`).  Mutation `MUT_TU_BUSY_NOTR` fails it.

## 9. References

design §2.3, §3.7; `spec/gpu/tu/ad_tu_addr.md`, `ad_tu_cache.md`, `ad_tu_filter.md`.

## 10. Status

v1 implemented (RTL, Verilator against tumodel, formal).

Changes from the original specification (what was feasible in v1):
- One filter path: the fp32 path (`ad_tu_ffilt`, `ad_tu_ffront`, `ad_tu_etc`, `ad_tu_eac`) and with it the 16-entry order FIFO and 4-entry completion queue are deferred; TEX_FORMAT (word 6) is not kept; the formats are the earlier codes.
- Depth compare (the .c forms, Dref) is deferred: SAMPLER[9] and tx_op[2] are ignored; depth formats sample nearest and return (D, 0, 0, 1).
- Cube maps (`ad_tu_cube` and children) and anisotropic filtering (`ad_tu_aniso`) are deferred; BC decode (`ad_tu_bc`) too.
- Multisampled images, RGB565 and texsz.s are deferred (TEX_IMAGE[15:12] ignored).
- `ta_ctl` / `tc_ctl` are 19 bits (the fields v1 uses), the internal links keep the original bit positions.
- Shared arithmetic (`am_*`) is plain Verilog operators.
