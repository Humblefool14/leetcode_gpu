// ad_tu_fword -- a lane's four result words of the 8-bit filter path (combinational).
// Spec: spec/gpu/tu/ad_tu_fword.md.  Model: the last-pass words of tumodel.Filter.pass_.
// Children: 4 x ad_tu_frnd (one per word).
//   outside the mask: 0;  texqlod: (λ' / 256 of [15:0], ... of [31:16]) -> words (level, λ'), 0, 0;
//   texsz: (value, 0, 0, 0);  gather: component c of texels 2, 3, 1, 0 (UNORM8 b / 255; a depth format:
//   component 0 the depth, 1-2 0.0, 3 1.0);  a depth format: (D, 0, 0, 1.0) of texel 0 (D32F the word,
//   D24 c / (2^24 - 1));  else the channels' sums A / (255 x 2^32).  Mutation: MUT_TU_FWORD_NOMASK.
module ad_tu_fword (                                                                                            // module header: parameters, then ports
    input  wire [159:0] i_a,                       // the lane's 4 channel sums A (40 bits each, R low)
    input  wire [127:0] i_lt,                      // the lane's 4 texels (texel 0 low)
    input  wire [31:0]  i_vw,                      // the lane's tc_value word
    input  wire [18:0]  i_ctl,                     // the pass's control
    input  wire         i_mk,                      // the lane is in the mask
    output wire [127:0] o_res                      // 4 words, R (word 0) low
);
    localparam [31:0] ONE = 32'h3F80_0000;         // 1.0
    wire        fbit   = i_ctl[1];                 // BGRA8 / D32F
    wire        nof    = i_ctl[2];                 // texsz / texqlod
    wire        depth  = i_ctl[8];                 // depth format
    wire        gather = i_ctl[13];                // gather
    wire [1:0]  comp   = i_ctl[15:14];             // its component
    wire        qlod   = i_ctl[16];                // texqlod
    // gather order: words 0-3 are texels 2, 3, 1, 0
    wire [31:0] gt [0:3];                                                                                       // the texels in gather order
    assign gt[0] = i_lt[95:64];                    // texel 2 (i0, j1)
    assign gt[1] = i_lt[127:96];                   // texel 3 (i1, j1)
    assign gt[2] = i_lt[63:32];                    // texel 1 (i1, j0)
    assign gt[3] = i_lt[31:0];                     // texel 0 (i0, j0)
    wire [1:0]  cb = (fbit && !comp[0]) ? {!comp[1], 1'b0} : comp;   // the byte of the component (BGRA swaps R, B)
    genvar w;                                                                                                   // generate loop index
    generate for (w = 0; w < 4; w = w + 1) begin : g_w                                                          // one copy per index
        // ---- choose the source of word w: a value to round (p, sh, sign) or a raw word ----
        reg  [79:0] p;                             // significand source
        reg  [6:0]  sh;                            // scale
        reg         ng;                            // sign
        reg         raw;                           // use rw instead of the rounding
        reg  [31:0] rw;                            // the raw word
        wire [31:0] rn;                            // the rounding
        wire [7:0]  gb  = gt[w] >> {cb, 3'b0};     // gather: the component's byte
        wire [15:0] qv  = (w == 0) ? i_vw[15:0] : i_vw[31:16];   // texqlod: this word's value
        wire [15:0] qa  = qv[15] ? (~qv + 16'd1) : qv;           // its magnitude
        always @(*) begin                                                                                       // combinational block
            p = 80'd0; sh = 7'd0; ng = 1'b0; raw = 1'b1; rw = 32'd0;                                            // default: the raw word 0
`ifdef MUT_TU_FWORD_NOMASK                                                                                      // mutation build only (see the header)
            if (1'b0) ;                            // mutation: masked lanes computed
`else
            if (!i_mk) ;                           // masked lane: 0
`endif
            else if (nof && qlod) begin            // texqlod: words 0, 1
                if (w < 2) begin raw = 1'b0; p = {64'b0, qa}; sh = 7'd8; ng = qv[15]; end                       // words 0, 1: value / 256, signed
            end else if (nof) begin                // texsz: word 0 the value
                if (w == 0) rw = i_vw;                                                                          // word 0: the value as is
            end else if (gather && depth) begin    // a depth gather
                if (comp == 2'd0) begin                                                                         // component 0: the depth
                    if (fbit) rw = gt[w];          // D32F: the word
                    else begin raw = 1'b0; p = gt[w][23:0] * 80'h1_000001_000001; sh = 7'd72; end  // D24
                end else if (comp == 2'd3) rw = ONE;   // alpha 1.0; G, B 0.0
            end else if (gather) begin             // a colour gather: b / 255
                raw = 1'b0; p = {72'b0, gb} * 80'h01_0101_0101; sh = 7'd40;                                     // byte / 255
            end else if (depth) begin              // a depth texel: (D, 0, 0, 1)
                if (w == 0) begin                                                                               // word 0: the depth
                    if (fbit) rw = i_lt[31:0];     // D32F
                    else begin raw = 1'b0; p = i_lt[23:0] * 80'h1_000001_000001; sh = 7'd72; end  // D24
                end else if (w == 3) rw = ONE;                                                                  // word 3: 1.0
            end else begin                         // the filtered channel: A / (255 x 2^32)                    // normal operation
                raw = 1'b0; p = i_a[40*w +: 40] * 80'h01_0101_0101; sh = 7'd72;                                 // A x 0x0101010101 x 2^-72
            end
        end
        ad_tu_frnd u_rn (.i_p(p), .i_sh(sh), .i_neg(ng), .o_f(rn));                                             // u_rn ad_tu_frnd: i_p, i_sh, i_neg, o_f
        assign o_res[32*w +: 32] = raw ? rw : rn;                                                               // the raw word or the rounding
    end endgenerate                                                                                             // end of the four words
endmodule
