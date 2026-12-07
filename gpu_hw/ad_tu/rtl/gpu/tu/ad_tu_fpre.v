// ad_tu_fpre -- a lane's weights for the 8-bit filter path (combinational).
// Spec: spec/gpu/tu/ad_tu_fpre.md.  Model: the W and bil_r weights of tumodel.Filter.pass_.
//   texel weights (bilinear): (256-fu)(256-fv), fu(256-fv), (256-fu)fv, fu fv  (they sum to 65536);
//   without bilinear 65536 for texel 0 and 0 for the others.
//   pass weight W = (fw or 256-fw) x (fl or 256-fl) by the pass's slice and level bits; 65536 for a quad
//   of a single pass.  Mutation: MUT_TU_FPRE_W3.
module ad_tu_fpre (                                                                                             // module header: parameters, then ports
    input  wire [31:0] i_wl,                       // the lane's {fw, fl, fv, fu}
    input  wire        i_bil,                      // bilinear pass
    input  wire        i_p17,                      // the pass's second slice
    input  wire        i_p18,                      // the pass's second level
    input  wire        i_one,                      // the quad has a single pass
    output wire [67:0] o_w,                        // texel weights, 17 bits each, texel 0 low
    output wire [16:0] o_wp                        // the pass weight
);
    wire [8:0]  fu  = {1'b0, i_wl[7:0]};           // u fraction
    wire [8:0]  fv  = {1'b0, i_wl[15:8]};          // v fraction
    wire [8:0]  fl  = {1'b0, i_wl[23:16]};         // second-level fraction
    wire [8:0]  fw  = {1'b0, i_wl[31:24]};         // second-slice fraction
    wire [8:0]  gu  = 9'd256 - fu;                 // 256 - fu
    wire [8:0]  gv  = 9'd256 - fv;                 // 256 - fv
    wire [16:0] w0  = i_bil ? gu * gv : 17'd65536; // texel 0 (i0, j0)
    wire [16:0] w1  = i_bil ? fu * gv : 17'd0;     // texel 1 (i1, j0)
    wire [16:0] w2  = i_bil ? gu * fv : 17'd0;     // texel 2 (i0, j1)
`ifdef MUT_TU_FPRE_W3                                                                                           // mutation build only (see the header)
    wire [16:0] w3  = i_bil ? fu * gv : 17'd0;     // mutation: the wrong weight
`else
    wire [16:0] w3  = i_bil ? fu * fv : 17'd0;     // texel 3 (i1, j1)
`endif
    assign o_w = {w3, w2, w1, w0};                                                                              // texel 0 in the low bits
    wire [8:0]  ws  = i_p17 ? fw : (9'd256 - fw);  // the slice factor
    wire [8:0]  wv  = i_p18 ? fl : (9'd256 - fl);  // the level factor
    assign o_wp = i_one ? 17'd65536 : ws * wv;     // the pass weight
endmodule
