// ad_tu_unnorm -- unnormalized texel coordinate: floor(f * 256) clamped to [-2^28, 2^28] (combinational).
// Spec: spec/gpu/tu/ad_tu_unnorm.md.  Model: tumodel.unnorm.  Child: ad_tu_fx32.
// Mutation: MUT_TU_UNNORM_NOCLAMP.
module ad_tu_unnorm (                                                                                           // module header: parameters, then ports
    input  wire [31:0] f,                          // fp32 coordinate in texels
    output wire [29:0] c                           // signed, 8 fraction bits
);
    wire [31:0] x;                                 // floor(f * 256), saturated to 32 bits
    ad_tu_fx32 u_fx (.f(f), .sh(5'd8), .q(x));     // the shared conversion with sh = 8                         // u_fx ad_tu_fx32: f, sh, q
    wire signed [31:0] xs = x;                     // signed view of the conversion
`ifdef MUT_TU_UNNORM_NOCLAMP                                                                                    // mutation build only (see the header)
    assign c = x[29:0];                                        // mutation: no clamp
`else
    assign c = (xs >  32'sh1000_0000) ? 30'h1000_0000          // above +2^28: clamp to +2^28
             : (xs < -32'sh1000_0000) ? 30'h3000_0000          // below -2^28: clamp to -2^28 (30-bit pattern)
             : x[29:0];                                        // in range: the low 30 bits are the value
`endif
endmodule
