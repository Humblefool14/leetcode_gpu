// ad_tu_fsum -- one channel's sum of the 8-bit filter path (combinational).
// Spec: spec/gpu/tu/ad_tu_fsum.md.  Model: the R and A lines of tumodel.Filter.pass_.
//   R = sum of the four texels' bytes x their weights (< 2^24: the weights sum to 65536)
//   A = (i_acc ? i_al : 0) + R x W          (A <= 255 x 2^32 over the passes: 40 bits)
// Mutation: MUT_TU_FSUM_NOACC.
module ad_tu_fsum (                                                                                             // module header: parameters, then ports
    input  wire [31:0] i_by,                       // the channel's byte of texels 0-3 (texel 0 low)
    input  wire [67:0] i_w,                        // their weights (17 bits each)
    input  wire [16:0] i_wp,                       // the pass weight W
    input  wire [39:0] i_al,                       // the lane's sum so far
    input  wire        i_acc,                      // not the first pass: add to the sum
    output wire [39:0] o_rr                        // the new sum
);
    wire [24:0] r = i_by[7:0]   * i_w[16:0]        // texel 0
                  + i_by[15:8]  * i_w[33:17]       // texel 1
                  + i_by[23:16] * i_w[50:34]       // texel 2
                  + i_by[31:24] * i_w[67:51];      // texel 3
    wire [41:0] rw = r * i_wp;                     // R x W
`ifdef MUT_TU_FSUM_NOACC                                                                                        // mutation build only (see the header)
    assign o_rr = rw[39:0];                        // mutation: the earlier passes dropped
`else
    assign o_rr = (i_acc ? i_al : 40'd0) + rw[39:0];   // accumulate
`endif
endmodule
