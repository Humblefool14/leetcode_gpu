# ad_tu_cache

RTL: `rtl/gpu/tu/ad_tu_cache.v`.  Parent: ad_tu.  Model: `tumodel.cache_texels`.

## 1. Purpose and place

The texture cache: TC_BYTES, 4-way set associative with tree PLRU, read only, lines from the AMB port, non-blocking misses through `ad_tu_mshr`; one pass of a quad (16 slots) at a time.  Children: `ad_tu_mshr`, `ad_ram_1r1w` (ad_common; one line a word, index {set, way}), 2 × `rec_arbiter` (ad_common; the first and the next slot to look up).

## 2. Parameters

| Name | Default | Meaning |
| --- | --- | --- |
| `ADDR_W` | `32` | GPU address width. |
| `LINE_BYTES` | `32` | AMB line size (8, 32 or 64). |
| `LINE_SHIFT` | `5` | log2(LINE_BYTES). |
| `TC_BYTES` | `8192` | Size; at least 8 lines (2 sets). |
| `NMSHR` | `4` | Lines in flight (≥ 2). |

## 3. Ports

| Name | Dir | Width | Meaning, handshake and timing |
| --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | Clock, synchronous reset. |
| `inv` | in | 1 | Invalidate every line; lines in flight are not installed. |
| `busy` | out | 1 | A pass inside, tc_valid, or a line in flight. |
| `ta_valid` / `ta_ready` | in / out | 1 | A pass (ta_ready in IDLE). |
| `ta_addr`, `ta_bord`, `ta_wts`, `ta_tag`, `ta_mask`, `ta_ctl`, `ta_value`, `ta_last` | in | 512, 16, 128, 16, 4, 19, 128, 1 | As ad_tu_addr's; used: ctl [0] bilinear, [1] format bit, [2] no fetch, [7:6] border class, [8] depth. |
| `tc_valid` / `tc_ready` | out / in | 1 | The pass's texels; held until taken. |
| `tc_texels` | out | 512 | 16 slots × 32 bits. |
| `tc_wts`, `tc_tag`, `tc_mask`, `tc_bord`, `tc_ctl`, `tc_value`, `tc_last` | out | | The pass's fields unchanged. |
| AMB `req_*` / `rsp_*` | | | As ad_tu; `req_tag` = the MSHR entry; reads only. |

## 4. Behaviour

- A slot is used when the pass fetches (ctl[2] = 0), its lane is in the mask, and it is slot 0 of the lane or the pass is bilinear (ctl[0]).  A used border slot is the raw border texel: colour 0, 0xFF000000, 0xFFFFFFFF by class; D24 0 or 0x00FFFFFF; D32F 0 or 1.0.  Other used slots are the word at their address (bits 1:0 ignored).  Unused slots are 0.
- Only the slots to look up are visited (a used slot that is not a border slot), in order, each found with `rec_arbiter` (the next one above the current); a pass with none goes straight to OUT.
- SCAN: a slot whose line is neither present, in flight nor arriving this cycle is requested (an MSHR entry allocated at the handshake), until the MSHR is full.
- Capture (from the first slot to look up): LOOK: the line arriving this cycle is taken from the response; a hit reads the RAM (READ, PLRU updated); a line in flight is waited for (WAIT on its entry); else requested (ISSUE) and waited for.  A slot evicted between SCAN and its capture misses again; capturing from the response always progresses.
- Refills install in the background in any state: the set's first invalid way, else the PLRU victim.  An error response gives the waiting slot 0 and is not installed; a response that was in flight across `inv` is delivered but not installed.

## 5. State machine

IDLE →(ta_valid)→ SCAN → LOOK ⇄ {READ, WAIT, ISSUE} → OUT →(tc_ready)→ IDLE; a pass with nothing to fetch goes IDLE → OUT.

## 6. Latency and throughput

Per slot looked up: SCAN one cycle (plus the wait for req_ready), capture 2 cycles on a hit (LOOK, READ), 1 when taken from a response, plus the memory latency of misses (up to NMSHR lines overlap).  A bilinear pass of four lanes on hits: about 50 cycles; a nearest pass of one lane: 4.  Unused and border slots cost nothing.

## 7. Corner cases and errors

`inv` while a pass is inside does not change its texels (memory contents do not change under the TU).

## 8. What the TB checks

`sim/tb/tb_ad_tu_cache.sv` (`PASS ad_tu_cache`): the ~3500 passes of the address stage against tumodel (every texel and every passed-through field) on `ad_amb_rom` (random accept and latency, out-of-order, up to 16 outstanding); with an 8 KiB and a 512-byte cache (evictions), with memory errors (ERR = 1), with invalidates between passes.  `MUT_TC_NOBYPASS` (a line arriving while scanned is requested again).

Formal (`formal/ad_tu_cache`, 10-bit addresses, 8-byte lines, 2 sets, 2 MSHR entries; a memory that answers only the requests in flight, in any order and latency, with each line's own pattern): `bmc` — every pass comes out with exactly the memory word, border texel or 0 in each slot and its fields unchanged; requests hold until taken (ad_common's `ad_amb_client_props`: valid, line, tag); passes hold until taken; a tag is never reused while its request is in flight; no line in two ways (an assertion inside the RTL under `AD_FV_TC`).  `prove_nodup` — no line in two ways, proven.  `MUT_TC_NOBYPASS` fails them.

## 9. References

`ad_tu_mshr.md`, `ad_tu_addr.md`.

## 10. Status

v1 implemented.  Changes from the original: one slot looked up a cycle through one RAM read port (the original: 4 banks, 4 texels a cycle); 4-byte texels only (no half-word / byte selection, no `tc_lo`); ta_ctl 19 bits.
