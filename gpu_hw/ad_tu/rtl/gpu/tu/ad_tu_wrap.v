// ad_tu_wrap -- an integer texel index into a level by its address mode: {border, index} (combinational).
// Spec: spec/gpu/tu/ad_tu_wrap.md.  Model: tumodel.wrap.
//   repeat i mod n;  mirrored repeat m = i mod 2n, m < n ? m : 2n - 1 - m;
//   clamp to edge clamp(i, 0, n - 1);  clamp to border the same, border = (i < 0 || i >= n).
// Precondition of the periodic modes (guaranteed by ad_tu_addr, proven by the harness under it):
// i in [-9, p + 7] for the period p (n or 2n).  The modulo then needs one correction for p >= 16 and a
// 5-bit remainder for p < 16, so no general divider is built.  Mutation: MUT_TU_WRAP_MIRROR.
module ad_tu_wrap (                                                                                             // module header: parameters, then ports
    input  wire [23:0] i,                          // signed texel index (after the texel offset)
    input  wire [15:0] n,                          // the level's size in texels (>= 1)
    input  wire [1:0]  mode,                       // 0 repeat, 1 mirrored repeat, 2 clamp to edge, 3 clamp to border
    output wire [16:0] w                           // {border texel, index}
);
    wire signed [23:0] is = i;                     // signed view of the index
    wire [16:0] p    = (mode == 2'd1) ? {n, 1'b0}  // mirrored: the period is 2n
                                      : {1'b0, n}; // repeat: n
    // --- i mod p, p >= 16: at most one correction ---
    wire signed [24:0] ip = {is[23], is} + $signed({8'b0, p});  // i + p (used when i < 0)
    wire signed [24:0] im = {is[23], is} - $signed({8'b0, p});  // i - p (used when i >= p)
    wire        ige  = !is[23] && ({1'b0, i[22:0]} >= {7'b0, p});  // i >= p
    wire [16:0] mbig = is[23] ? ip[16:0]           // negative: + p
                     : ige    ? im[16:0]           // a period above: - p
                     : i[16:0];                    // already inside
    // --- i mod p, p < 16: (i + 9) mod p - (9 mod p), + p when negative ---
    wire [4:0]  i9   = i[4:0] + 5'd9;              // i + 9 in [0, p + 16] <= 31 (exact in 5 bits)
    wire [3:0]  ps   = p[3:0];                     // the small period (1..15)
    wire [3:0]  r9   = i9 % {1'b0, ps};            // (i + 9) mod p: a 5-bit by 4-bit remainder
    wire [3:0]  n9   = 5'd9 % {1'b0, ps};          // 9 mod p
    wire [4:0]  d9   = {1'b0, r9} - {1'b0, n9};    // r9 - n9 in (-p, p)
    wire [3:0]  msml = d9[4] ? (d9[3:0] + ps)      // negative: + p
                             : d9[3:0];            // else as is
    wire [16:0] md   = (p >= 17'd16) ? mbig : {13'b0, msml};    // i mod p
    // --- the index by mode ---
    wire        neg  = is[23];                     // i < 0
    wire        over = !neg && ({1'b0, i[22:0]} >= {8'b0, n});  // i >= n
    wire [15:0] cl   = neg ? 16'd0 : over ? (n - 16'd1) : i[15:0];   // clamp(i, 0, n - 1)
`ifdef MUT_TU_WRAP_MIRROR                                                                                       // mutation build only (see the header)
    wire [16:0] fold = {n, 1'b0} - md;             // mutation: 2n - m (off by one)
`else
    wire [16:0] fold = {n, 1'b0} - 17'd1 - md;     // 2n - 1 - m (mirror's second half)
`endif
    wire [15:0] idx  = (mode == 2'd0) ? md[15:0]   // repeat
                     : (mode == 2'd1) ? ((md < {1'b0, n}) ? md[15:0] : fold[15:0])   // mirrored repeat
                     : cl;                         // the two clamps
    wire        bord = (mode == 2'd3) && (neg || over);   // clamp to border outside the level
    assign w = {bord, idx};                        // {border, index}
endmodule
