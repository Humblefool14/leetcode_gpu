// ad_tu_layer -- Vulkan's array layer clamp(RNE(f), 0, cnt - 1) of an fp32 (combinational).
// Spec: spec/gpu/tu/ad_tu_layer.md.  Model: tumodel.layer.
// NaN, zeros, denormals and negative values give 0; values >= 2^23 (and +infinity) give cnt - 1.
// Mutation: MUT_TU_LAYER_TRUNC.
module ad_tu_layer (                                                                                            // module header: parameters, then ports
    input  wire [31:0] f,                          // fp32 layer coordinate (word 4 of the lane)
    input  wire [15:0] cnt,                        // the image's layer count (0 reads as 1)
    output wire [15:0] l                           // the layer
);
    wire [15:0] cn   = (cnt == 16'd0) ? 16'd1 : cnt;   // 0 reads as 1
    wire [15:0] top  = cn - 16'd1;                 // the last layer
    wire [7:0]  e    = f[30:23];                   // biased exponent
    wire        zero = f[31] || (e == 8'd0) ||     // negative, zero, denormal ...
                       (e == 8'hFF && |f[22:0]);   // ... or NaN: layer 0
    wire [23:0] m    = {1'b1, f[22:0]};            // significand: f = m * 2^(e - 150)
    wire [8:0]  k    = 9'd150 - {1'b0, e};         // right shift of m (as 9-bit two's complement)
    wire        huge = (e >= 8'd150);              // k <= 0: f >= 2^23, an integer above any count
    wire        tiny = !huge && (k > 9'd24);       // f < 0.5: rounds to 0
    wire [4:0]  rs   = k[4:0];                     // right shift 1..24 (when neither huge nor tiny)
    wire [23:0] q    = m >> rs;                    // integer part
    wire [23:0] rem  = m & ~(24'hFFFFFF << rs);    // fraction bits
    wire [23:0] half = 24'd1 << (rs - 5'd1);       // one half in units of the fraction
`ifdef MUT_TU_LAYER_TRUNC                                                                                       // mutation build only (see the header)
    wire        up   = 1'b0;                       // mutation: truncation
`else
    wire        up   = (rem > half) || (rem == half && q[0]);   // round to nearest, ties to even
`endif
    wire [24:0] r    = {1'b0, q} + {24'b0, up};    // the rounded value (< 2^24)
    assign l = zero ? 16'd0                        // negative / zero / NaN
             : huge ? top                          // beyond every layer
             : tiny ? 16'd0                        // rounds to 0
             : (r > {9'b0, top}) ? top             // clamp to the last layer
             : r[15:0];                            // in range
endmodule
