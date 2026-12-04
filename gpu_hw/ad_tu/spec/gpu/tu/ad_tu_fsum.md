# ad_tu_fsum

RTL: `rtl/gpu/tu/ad_tu_fsum.v`.  Parent: ad_tu_filter (one per lane and channel).

## 1. Purpose and place

One channel's sum: R = Σ byte × weight over the four texels, A = (i_acc ? i_al : 0) + R × W (combinational).

## 3. Ports

`i_by` (32: 4 bytes), `i_w` (68), `i_wp` (17), `i_al` (40), `i_acc` / `o_rr` (40).  6 ports.

## 4. Behaviour

R < 2^24 (the weights sum to 65536); A ≤ 255 × 2^32 over the passes (40 bits).

## 8. What the TB checks

Through `tb_ad_tu_filter`.  Formal (proven): filtering a constant channel gives it (R = 65536 b; b a power of two, where the products are shifts); a later pass adds its R × W to the sum given.  `MUT_TU_FSUM_NOACC` fails it.

## 10. Status

v1 implemented (combinational; the original split it over pipeline cycles 5-11).
