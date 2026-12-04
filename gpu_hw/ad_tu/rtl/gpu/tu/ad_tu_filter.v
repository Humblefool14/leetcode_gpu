// ad_tu_filter -- the TU's 8-bit filter path: RGBA8 / BGRA8 UNORM nearest, bilinear and the passes of
// mip linear and 3D linear filtering; D24 / D32F texels (nearest); gather; texsz and texqlod results.
// Spec: spec/gpu/tu/ad_tu_filter.md.  Model: tumodel.Filter.
// Children: 4 x ad_tu_fpre, 16 x ad_tu_fsum, 4 x ad_tu_fword, ad_fifo (the 4-quad return queue).
// A pass is taken whenever the return queue has room (tc_ready = !full): every lane and channel in one
// cycle; a pass with more to follow (tc_ctl[4]) only updates the sums; the last pass pushes the quad.
// Mutation: MUT_TU_FILT_PUSHALL (formal/ad_tu_filter must fail).
module ad_tu_filter (                                                                                           // module header: parameters, then ports
    input  wire          clk,                      // gclk
    input  wire          rst_n,                    // synchronous reset, active low
    // from ad_tu_cache
    input  wire          tc_valid,                 // the texels of a pass
    output wire          tc_ready,                 // taken
    input  wire [511:0]  tc_texels,                // 16 slots x 32 bits
    input  wire [127:0]  tc_wts,                   // 4 lanes x {fw, fl, fv, fu}
    input  wire [15:0]   tc_tag,                   // tag
    input  wire [3:0]    tc_mask,                  // lanes
    input  wire [18:0]   tc_ctl,                   // control
    input  wire [127:0]  tc_value,                 // per-lane value
    input  wire          tc_last,                  // last
    output wire          idle,                     // no quad inside (no pass pending, queue empty)
    // return to the SU
    output wire          tr_valid,                 // a quad (in request order)
    input  wire          tr_ready,                 // taken
    output wire [15:0]   tr_tag,                   // tag
    output wire [511:0]  tr_data,                  // 4 lanes x RGBA fp32
    output wire          tr_last                   // last
);
    wire        q_full, q_empty;                   // return queue state
    wire [2:0]  q_count_unused;                                                                                 // queue count (not needed)
    assign tc_ready = !q_full;                     // room for a result
    wire        fire  = tc_valid && tc_ready;      // a pass is taken
    wire        more  = tc_ctl[4];                 // a later pass follows
    wire        acc   = tc_ctl[5];                 // not the first pass
    wire        one   = !more && !acc;             // a single-pass quad
    reg  [39:0] A [0:15];                          // the sums, lane * 4 + channel
    reg         mid;                               // a quad's earlier passes are taken, its last not yet
    wire [39:0] nA [0:15];                         // the sums after this pass
    wire [511:0] res;                              // the quad's words (last pass)
    genvar l, c;                                                                                                // generate loop index
    generate for (l = 0; l < 4; l = l + 1) begin : g_l                                                          // one copy per index
        wire [127:0] lt = tc_texels[128*l +: 128]; // the lane's texels
        wire [67:0]  w;                            // texel weights
        wire [16:0]  wp;                           // pass weight
        ad_tu_fpre u_pre (.i_wl(tc_wts[32*l +: 32]), .i_bil(tc_ctl[0]), .i_p17(tc_ctl[17]),                     // u_pre ad_tu_fpre: i_wl, i_bil, i_p17
                          .i_p18(tc_ctl[18]), .i_one(one), .o_w(w), .o_wp(wp));                                 // u_pre (cont.): i_p18, i_one, o_w, o_wp
        for (c = 0; c < 4; c = c + 1) begin : g_c                                                               // one sum per channel
            localparam [1:0] CB = c;               // the channel
            // the channel's byte of each texel: BGRA8 (tc_ctl[1]) swaps R and B
            wire [1:0]  b  = (tc_ctl[1] && !CB[0]) ? {!CB[1], 1'b0} : CB;                                       // the channel's byte
            wire [31:0] by = {lt[96 + 8*b +: 8], lt[64 + 8*b +: 8], lt[32 + 8*b +: 8], lt[8*b +: 8]};           // that byte of texels 3, 2, 1, 0
            ad_tu_fsum u_sum (.i_by(by), .i_w(w), .i_wp(wp), .i_al(A[4*l + c]), .i_acc(acc), .o_rr(nA[4*l + c]));  // u_sum ad_tu_fsum: i_by, i_w, i_wp, i_al, i_acc, o_rr
        end
        ad_tu_fword u_word (.i_a({nA[4*l + 3], nA[4*l + 2], nA[4*l + 1], nA[4*l]}), .i_lt(lt),                  // u_word ad_tu_fword: i_a, i_lt
                            .i_vw(tc_value[32*l +: 32]), .i_ctl(tc_ctl), .i_mk(tc_mask[l]),                     // u_word (cont.): i_vw, i_ctl, i_mk
                            .o_res(res[128*l +: 128]));                                                         // u_word (cont.): o_res
    end endgenerate                                                                                             // end of the lanes
    integer k;                                                                                                  // loop index
    always @(posedge clk) begin                                                                                 // registers: updated at the rising edge
        if (!rst_n)                                                                                             // synchronous reset
            mid <= 1'b0;                           // between quads
        else if (fire) begin                                                                                    // a pass taken
            for (k = 0; k < 16; k = k + 1) A[k] <= nA[k];   // keep the sums for the next pass
            mid <= more;                           // inside a quad while passes follow
        end
    end
    wire [528:0] q_dout;                           // {last, tag, data}
`ifdef MUT_TU_FILT_PUSHALL                                                                                      // mutation build only (see the header)
    ad_fifo #(.W(529), .DEPTH(4)) u_q (.clk(clk), .rst_n(rst_n), .push(fire),      // mutation: every pass returns  // u_q ad_fifo: W, DEPTH, push
`else
    ad_fifo #(.W(529), .DEPTH(4)) u_q (.clk(clk), .rst_n(rst_n), .push(fire && !more),                          // u_q ad_fifo: W, DEPTH, push
`endif
                                       .din({tc_last, tc_tag, res}), .pop(tr_valid && tr_ready),                // u_q (cont.): din, pop
                                       .dout(q_dout), .empty(q_empty), .full(q_full), .count(q_count_unused));  // u_q (cont.): dout, empty, full, count
    assign tr_valid = !q_empty;                                                                                 // a quad waits
    assign tr_data  = q_dout[511:0];                                                                            // its words
    assign tr_tag   = q_dout[527:512];                                                                          // its tag
    assign tr_last  = q_dout[528];                                                                              // its last
    assign idle     = !mid && q_empty;                                                                          // nothing inside
endmodule
