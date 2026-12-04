// ad_tu_fx32 -- floor(f * 2^sh) of an fp32, saturated to a signed 32-bit integer (combinational).
// Spec: spec/gpu/tu/ad_tu_fx32.md.  Model: tumodel.fx32.
// Zero, denormals and NaN give 0; infinities and results >= 2^31 saturate (0x7FFFFFFF, or 0x80000000
// when negative).  Negative values round toward -inf: -(q + sticky), the sticky being the OR of the
// significand bits shifted out.  Mutation: MUT_TU_FX_NOSTICKY (formal/ad_tu_fx32 must fail).
module ad_tu_fx32 (                                                                                             // module header: parameters, then ports
    input  wire [31:0] f,                          // fp32 operand (IEEE-754 bit pattern)
    input  wire [4:0]  sh,                         // scale: the result is floor(f * 2^sh)
    output reg  [31:0] q                           // two's complement result
);
    wire        sgn   = f[31];                     // sign bit of the operand
    wire [7:0]  e     = f[30:23];                  // biased exponent
    wire        nanz  = (e == 8'd0) ||             // zero or denormal (flushed) ...
                        (e == 8'hFF && |f[22:0]);  // ... or NaN: all give 0
    wire [23:0] m     = {1'b1, f[22:0]};           // significand with the hidden one (value m * 2^(e-150))
    wire signed [10:0] k = $signed({3'b0, e})      // k = e - 150 + sh: the left shift of m
                         - 11'sd150                                                                             // - 150 (the significand's binary point)
                         + $signed({6'b0, sh});                                                                 // + sh
    wire        sat   = (k >= 11'sd8);             // m << 8 >= 2^31: out of range (infinity included)
    wire [10:0] nk    = -k;                        // right-shift amount when k < 0
    wire        far   = (nk >= 11'd24);            // shifted entirely out: q = 0, sticky = 1
    wire [4:0]  rs    = nk[4:0];                   // right shift 1..23 (when !far)
    wire [23:0] rq    = m >> rs;                   // integer part of a right shift
    wire [23:0] rmask = ~(24'hFFFFFF << rs);       // the bits shifted out by rs
`ifdef MUT_TU_FX_NOSTICKY                                                                                       // mutation build only (see the header)
    wire        rst_b = 1'b0;                      // mutation: negatives truncate toward 0
`else
    wire        rst_b = |(m & rmask);              // sticky of a right shift
`endif
    wire [30:0] lq    = {7'b0, m} << k[2:0];       // left shift 0..7 (< 2^31)
    reg  [31:0] mag;                               // |floor| before the sign: q + sticky for negatives
    always @(*) begin                              // select the magnitude and apply the sign                   // combinational block
        if (k >= 11'sd0)                           // left shift: exact, no sticky
            mag = {1'b0, lq};                      // m << k
        else if (far)                              // everything shifted out
            mag = sgn ? 32'd1 : 32'd0;             // floor of a tiny value: -1 or 0
        else                                       // right shift by 1..23
            mag = {8'b0, rq} + (sgn ? {31'b0, rst_b} : 32'd0);  // negatives round away from 0 (floor)
        if (nanz)                                  // zero, denormal, NaN
            q = 32'd0;                             // read as 0
        else if (sat)                              // too large in magnitude (or infinite)
            q = sgn ? 32'h8000_0000 : 32'h7FFF_FFFF;   // saturate by the sign
        else                                       // in range
            q = sgn ? (~mag + 32'd1) : mag;        // two's complement of a negative value
    end
endmodule
