// ad_tu_coord -- a normalized texture coordinate with 24 fraction bits, before x size (combinational).
// Spec: spec/gpu/tu/ad_tu_coord.md.  Model: tumodel.coord.
//   repeat (mode 0)          floor(f * 2^24) mod 2^24
//   mirrored repeat (1)      floor(f * 2^24) mod 2^25   (the fold is done on integer texels, ad_tu_wrap)
//   clamp to edge/border (2, 3)  floor(f * 2^24) clamped to [-16, 17] * 2^24
// Zero, denormals and NaN give 0.  Infinities need no special case: as a huge finite value they give 0
// for the periodic modes (a multiple of 2^25) and the clamp's ends.  Mutation: MUT_TU_COORD_MOD24.
module ad_tu_coord (                                                                                            // module header: parameters, then ports
    input  wire [31:0] f,                          // fp32 coordinate (1.0 = the whole level)
    input  wire [1:0]  mode,                       // VkSamplerAddressMode: 0 repeat, 1 mirrored, 2 edge, 3 border
    output reg  [29:0] c                           // signed, 24 fraction bits
);
    wire        sgn  = f[31];                      // sign of the coordinate
    wire [7:0]  e    = f[30:23];                   // biased exponent
    wire        nanz = (e == 8'd0) || (e == 8'hFF && |f[22:0]);  // zero, denormal, NaN -> 0
    wire [23:0] m    = {1'b1, f[22:0]};            // significand: f * 2^24 = m * 2^(e - 126)
    wire signed [9:0] k = $signed({2'b0, e}) - 10'sd126;   // left shift of m (-126 .. 129)
    wire        big  = (k >= 10'sd25);             // m << k is a multiple of 2^25 (and >= 2^48)
    wire [9:0]  nk   = -k;                         // right shift when k < 0
    wire        far  = (nk >= 10'd24);             // all bits shifted out
    wire [4:0]  rs   = nk[4:0];                    // right shift 1..23
    wire [23:0] rq   = m >> rs;                    // integer part of a right shift
    wire        rstk = |(m & ~(24'hFFFFFF << rs)); // sticky of a right shift
    wire [47:0] lq   = {24'b0, m} << k[4:0];       // left shift 0..24 (when !big and k >= 0)
    reg  [48:0] mag;                               // |floor(f * 2^24)| + sticky (negatives)
    reg  [48:0] t;                                 // floor(f * 2^24), two's complement, 49 bits
    always @(*) begin                                                                                           // combinational block
        if (k >= 10'sd0)                           // integer or larger
            mag = {1'b0, lq};                      // exact (low 25 bits are 0 when big)
        else if (far)                              // |f * 2^24| < 1
            mag = {48'b0, sgn};                    // floor: 0, or -1 for negatives
        else                                       // fraction bits shifted out
            mag = {25'b0, rq} + {48'b0, sgn & rstk};   // floor of a negative = -(q + sticky)
        t = sgn ? (~mag + 49'd1) : mag;            // signed value
        if (nanz)                                  // zero, denormal, NaN
            c = 30'd0;                             // read as 0
        else if (mode == 2'd0)                     // repeat: the period is 1.0 = 2^24
            c = big ? 30'd0 : {6'b0, t[23:0]};     // t mod 2^24 (two's complement low bits)
        else if (mode == 2'd1)                     // mirrored repeat: the period is 2.0 = 2^25
`ifdef MUT_TU_COORD_MOD24                                                                                       // mutation build only (see the header)
            c = big ? 30'd0 : {6'b0, t[23:0]};     // mutation: the mirrored period read as 1.0
`else
            c = big ? 30'd0 : {5'b0, t[24:0]};     // t mod 2^25
`endif
        else if (big || ($signed(t) > $signed(49'h11000000)))      // beyond 17 * 2^24 (or huge)
            c = sgn ? 30'h3000_0000 : 30'h1100_0000;               // the end of the sign: -16 or 17
        else if ($signed(t) < -$signed(49'h1000_0000))             // below -16 * 2^24
            c = 30'h3000_0000;                                     // -2^28
        else                                                       // inside [-16, 17]
            c = t[29:0];                                           // the value itself
    end
endmodule
