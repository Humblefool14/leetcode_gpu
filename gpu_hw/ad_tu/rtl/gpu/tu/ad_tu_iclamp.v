// ad_tu_iclamp -- a signed integer clamped into [0, n - 1] (texf's coordinates; combinational).
// Spec: spec/gpu/tu/ad_tu_iclamp.md.  Model: tumodel.iclamp.  Mutation: MUT_TU_ICLAMP_N.
module ad_tu_iclamp (                                                                                           // module header: parameters, then ports
    input  wire [32:0] v,                          // signed value (a 32-bit coordinate plus an offset)
    input  wire [15:0] n,                          // the level's size (>= 1)
    output wire [15:0] c                           // clamp(v, 0, n - 1)
);
    wire neg  = v[32];                             // v < 0
    wire over = !neg && (v[31:0] >= {16'b0, n});   // v >= n
    assign c = neg  ? 16'd0                        // below the level: 0
`ifdef MUT_TU_ICLAMP_N                                                                                          // mutation build only (see the header)
             : over ? n                            // mutation: one past the last texel
`else
             : over ? (n - 16'd1)                  // beyond: the last texel
`endif
             : v[15:0];                            // inside
endmodule
