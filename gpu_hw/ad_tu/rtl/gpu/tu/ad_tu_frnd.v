// ad_tu_frnd -- fp32 of p x 2^-sh, rounded to nearest even (combinational).
// Spec: spec/gpu/tu/ad_tu_frnd.md.  Model: tumodel.frnd.  Child: ad_lzc (the msb of p).
// p = 0 gives +0.  The callers' ranges keep the result normal (no overflow, no denormal):
//   A x 0x0101010101, sh 72 (a filtered UNORM8 channel); b x 0x0101010101, sh 40 (a byte b / 255);
//   c x (2^48 + 2^24 + 1), sh 72 (D24 c / (2^24 - 1)); |v|, sh 8 (texqlod's 8-fraction-bit values).
// Mutations: MUT_TU_RNDTRUNC truncates instead of rounding (the filter simulation must catch it);
// MUT_TU_RND_EXP loses the exponent carry of a round-up (formal/ad_tu_frnd must fail).
module ad_tu_frnd (                                                                                             // module header: parameters, then ports
    input  wire [79:0] i_p,                        // unsigned significand source
    input  wire [6:0]  i_sh,                       // the value is p x 2^-sh
    input  wire        i_neg,                      // the sign
    output wire [31:0] o_f                         // fp32
);
    wire [6:0]  n;                                 // msb position of p
    wire [6:0]  lz_unused;                         // leading zeros (not needed)
    wire        pz;                                // p == 0
    ad_lzc #(.W(80)) u_lz (.in(i_p), .lzc(lz_unused), .msb(n), .zero(pz));                                      // u_lz ad_lzc: W, in, lzc, msb, zero
    wire [103:0] pn  = {24'b0, i_p} << (7'd103 - n);   // p normalized: its msb at bit 103
    wire [23:0]  man = pn[103:80];                 // 24 significant bits
    wire         g   = pn[79];                     // the guard bit (one half)
    wire         stk = |pn[78:0];                  // the bits below it
`ifdef MUT_TU_RNDTRUNC                                                                                          // mutation build only (see the header)
    wire         up  = 1'b0;                       // mutation: truncation
`else
    wire         up  = g && (stk || man[0]);       // round to nearest, ties to even
`endif
    wire [24:0]  mr  = {1'b0, man} + {24'b0, up};  // rounded significand (2^24 on a carry out)
    wire         co  = mr[24];                     // the rounding carried into a new power of two
`ifdef MUT_TU_RND_EXP                                                                                           // mutation build only (see the header)
    wire [8:0]   ex  = {2'b0, n} + 9'd127 - {2'b0, i_sh};               // mutation: the carry lost
`else
    wire [8:0]   ex  = {2'b0, n} + 9'd127 - {2'b0, i_sh} + {8'b0, co};   // biased exponent
`endif
    wire [22:0]  fr  = co ? 23'd0 : mr[22:0];      // fraction (1.000... after a carry)
    assign o_f = pz ? 32'd0 : {i_neg, ex[7:0], fr};                                                             // +0, or {sign, exponent, fraction}
endmodule
