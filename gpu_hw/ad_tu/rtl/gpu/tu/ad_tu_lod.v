// ad_tu_lod -- texb's level of detail along one axis of the quad (combinational).
// Spec: spec/gpu/tu/ad_tu_lod.md.  Model: tumodel.lod_axis.  Children: 3 x ad_tu_fx32, 2 x ad_lzc.
// With A0..A2 = floor(x * 2^16) of lanes 0-2's coordinate and m = max(|A1 - A0|, |A2 - A0|):
//   lam = L2(m) + L2(size) - 4096,  L2(x) = 256 * msb(x) + the 8 bits below the msb
// (log2 with 8 fraction bits, the 16 fraction bits of A removed by the 4096); -32768 for m = 0 or !en.
// ad_tu_addr instantiates one per axis (u, v, w) and takes the largest.  Mutation: MUT_TU_LOD_NOSIZE.
module ad_tu_lod (                                                                                              // module header: parameters, then ports
    input  wire [95:0]  a,                         // the axis' coordinate of lanes 0, 1, 2 (fp32, lane 0 low)
    input  wire [15:0]  size,                      // level 0's size along the axis (>= 1)
    input  wire         en,                        // the axis counts (w: only for a 3D image)
    output wire [16:0]  lam                        // signed, 8 fraction bits
);
    wire [31:0] a0, a1, a2;                        // fixed point, 16 fraction bits
    ad_tu_fx32 u_f0 (.f(a[31:0]),  .sh(5'd16), .q(a0));   // lane 0                                             // u_f0 ad_tu_fx32: f, sh, q
    ad_tu_fx32 u_f1 (.f(a[63:32]), .sh(5'd16), .q(a1));   // lane 1 (the x neighbour)                           // u_f1 ad_tu_fx32: f, sh, q
    ad_tu_fx32 u_f2 (.f(a[95:64]), .sh(5'd16), .q(a2));   // lane 2 (the y neighbour)                           // u_f2 ad_tu_fx32: f, sh, q
    wire signed [32:0] d1 = $signed({a1[31], a1}) - $signed({a0[31], a0});  // A1 - A0
    wire signed [32:0] d2 = $signed({a2[31], a2}) - $signed({a0[31], a0});  // A2 - A0
    wire [32:0] m1 = d1[32] ? -d1 : d1;            // |A1 - A0| (fits 33 bits unsigned)
    wire [32:0] m2 = d2[32] ? -d2 : d2;            // |A2 - A0|
    wire [32:0] m  = (m1 > m2) ? m1 : m2;          // the larger difference
    wire [5:0]  nm;                                // msb of m (0..32)
    wire [4:0]  ns;                                // msb of size (0..15)
    wire        mz, sz_unused;                     // m == 0; (size is never 0)
    wire [5:0]  lzm_unused;                        // leading zeros (not needed)
    wire [4:0]  lzs_unused;                        // leading zeros (not needed)
    ad_lzc #(.W(33)) u_lm (.in(m), .lzc(lzm_unused), .msb(nm), .zero(mz));          // msb of m                 // u_lm ad_lzc: W, in, lzc, msb, zero
    ad_lzc #(.W(16)) u_ls (.in(size), .lzc(lzs_unused), .msb(ns), .zero(sz_unused)); // msb of size             // u_ls ad_lzc: W, in, lzc, msb, zero
    wire [40:0] mf = ({m, 8'b0}) >> nm;            // m * 256 / 2^msb: 1.xxxxxxxx in 9 bits
    wire [23:0] sf = ({size, 8'b0}) >> ns;         // size * 256 / 2^msb
    wire signed [16:0] l2s = $signed({1'b0, nm, mf[7:0]})      // L2(m) = 256 msb + 8 fraction bits
`ifdef MUT_TU_LOD_NOSIZE                                                                                        // mutation build only (see the header)
                           + 17'sd0                            // mutation: the size ignored
`else
                           + $signed({3'b0, ns, sf[7:0]})      // + L2(size)
`endif
                           - 17'sd4096;                        // - 16 * 256 (A's fraction bits)
    assign lam = (mz || !en) ? 17'h18000 : l2s;    // -32768 when the axis has no difference
endmodule
