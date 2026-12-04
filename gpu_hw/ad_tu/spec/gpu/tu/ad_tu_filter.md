# ad_tu_filter

RTL: `rtl/gpu/tu/ad_tu_filter.v`.  Parent: ad_tu.  Model: `tumodel.Filter`.

## 1. Purpose and place

The TU's 8-bit filter path: RGBA8 / BGRA8 UNORM nearest and bilinear, accumulated over the passes of mip linear and 3D linear filtering; D24 and D32F texels (nearest); gather; the results of texsz and texqlod.  Children: 4 × `ad_tu_fpre`, 16 × `ad_tu_fsum`, 4 × `ad_tu_fword` (16 × `ad_tu_frnd`), `ad_fifo` (ad_common: the 4-quad return queue).

## 3. Ports

| Name | Dir | Width | Meaning |
| --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | Clock, synchronous reset. |
| `tc_valid` / `tc_ready` | in / out | 1 | A pass; tc_ready = the return queue is not full. |
| `tc_texels`, `tc_wts`, `tc_tag`, `tc_mask`, `tc_ctl`, `tc_value`, `tc_last` | in | 512, 128, 16, 4, 19, 128, 1 | As ad_tu_cache's. |
| `idle` | out | 1 | No quad between its passes and the queue empty. |
| `tr_valid` / `tr_ready`, `tr_tag`, `tr_data`, `tr_last` | out / in | | The returned quad (the queue's head). |

## 4. Behaviour

Per lane and channel, with a, b, c, d the channel's bytes of texels 0-3 (BGRA8: R and B swapped) and fu, fv, fl, fw the lane's weights:
- bilinear (ctl[0]): R = (a(256 − fu) + b fu)(256 − fv) + (c(256 − fu) + d fu) fv; else R = a × 65536;
- passes: A = (ctl[5] ? A : 0) + R × W, W = (ctl[17] ? fw : 256 − fw) × (ctl[18] ? fl : 256 − fl), W = 65536 for a single-pass quad; a pass with ctl[4] returns nothing;
- the last pass: each channel A / (255 × 2^32) as fp32 = RNE(A × 0x0101010101) × 2^−72 (exactly the correctly rounded a/255 for one pass);
- a depth format (ctl[8]) without gather: (D, 0, 0, 1.0) of texel 0, D32F the word, D24 RNE(c × (2^48 + 2^24 + 1)) × 2^−72 = the correctly rounded c / (2^24 − 1);
- gather (ctl[13]): words 0-3 = component ctl[15:14] of texels 2, 3, 1, 0, each b / 255 (a depth format: component 0 the depth, 1-2 0.0, 3 1.0);
- texsz (ctl[2]): (value, 0, 0, 0); texqlod (ctl[2], ctl[16]): (value[15:0] / 256, value[31:16] / 256, 0, 0), signed, exact;
- lanes outside the mask: four zeros.

## 5. State machine

None beyond `mid` (a quad between its passes); every pass is taken in one cycle when the queue has room.

## 6. Latency and throughput

One pass a cycle; a quad's result is in the queue the cycle after its last pass.

## 8. What the TB checks

`sim/tb/tb_ad_tu_filter.sv` (`PASS ad_tu_filter`): the passes of 2400 random quads with the model's texels (`filter_in.txt`), random gaps and tr_ready, every word of every quad against tumodel; `MUT_TU_RNDTRUNC` fails it.  The model checks its conversions against plain floating point (all 256 bytes, the D24 ends).

Formal (`formal/ad_tu_filter`, proven): one result per quad, at most 4 waiting, tr_valid exactly while one waits, results held until taken, idle exactly when empty and between quads, results in order (a solver-chosen quad's tag after exactly the quads ahead of it).  `MUT_TU_FILT_PUSHALL` fails it.

## 10. Status

v1 implemented.  Changes from the original: depth compare, the RGB565 / R8 / R8G8 / D16 conversions and the component swizzle are deferred (TEX_FORMAT); the 18-stage pipeline is one combinational stage (a pass a cycle, results through the FIFO); `idle` no longer gates a second path.
