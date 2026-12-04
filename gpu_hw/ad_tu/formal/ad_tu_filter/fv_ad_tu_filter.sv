// fv_ad_tu_filter: quads in and out.
//   one result per quad (a pass without ta_ctl[4]); at most 4 waiting; tr_valid exactly while one waits;
//   the result holds until taken; idle exactly when nothing waits and no quad is between its passes;
//   results leave in order: a solver-chosen quad's tag comes out after exactly the quads ahead of it.
// Environment: a quad's passes are marked as ad_tu_addr marks them (ta_ctl[5] on all but the first).
module fv_ad_tu_filter (input wire clk);
    (* anyseq *) reg rst_n, tc_valid, tr_ready, tc_last, watch;
    (* anyseq *) reg [511:0] tc_texels; (* anyseq *) reg [127:0] tc_wts, tc_value; (* anyseq *) reg [15:0] tc_tag;
    (* anyseq *) reg [3:0] tc_mask; (* anyseq *) reg [18:0] tc_ctl;
    wire tc_ready, idle, tr_valid, tr_last; wire [15:0] tr_tag; wire [511:0] tr_data;
    ad_tu_filter dut (.clk(clk), .rst_n(rst_n), .tc_valid(tc_valid), .tc_ready(tc_ready), .tc_texels(tc_texels),
        .tc_wts(tc_wts), .tc_tag(tc_tag), .tc_mask(tc_mask), .tc_ctl(tc_ctl), .tc_value(tc_value), .tc_last(tc_last),
        .idle(idle), .tr_valid(tr_valid), .tr_ready(tr_ready), .tr_tag(tr_tag), .tr_data(tr_data), .tr_last(tr_last));
    reg init = 1'b1, mid, armed, hold; reg [2:0] wn, pos; reg [15:0] wtag, ptag;
    wire fire = tc_valid && tc_ready, done = fire && !tc_ctl[4], pop = tr_valid && tr_ready;
    always @(*) begin
        if (init) assume (!rst_n);
        if (tc_valid) assume (tc_ctl[5] == mid);
        if (rst_n && !init) begin
            assert (wn <= 3'd4);
            assert (tr_valid == (wn != 3'd0));
            assert (tc_ready == (wn != 3'd4));
            assert (idle == (wn == 3'd0 && !mid));
            if (hold) assert (tr_valid && tr_tag == ptag);
            if (armed && pop && pos == 3'd0) assert (tr_tag == wtag);
            if (armed) assert (pos < wn);
        end
    end
    always @(posedge clk) begin
        init <= 1'b0;
        hold <= rst_n && tr_valid && !tr_ready; ptag <= tr_tag;
        if (!rst_n) begin mid <= 1'b0; wn <= 3'd0; armed <= 1'b0; end
        else begin
            if (fire) mid <= tc_ctl[4];
            wn <= wn + done - pop;
            if (armed && pop) begin if (pos == 3'd0) armed <= 1'b0; else pos <= pos - 3'd1; end
            if (!armed && done && watch) begin armed <= 1'b1; wtag <= tc_tag; pos <= wn - pop; end
        end
    end
endmodule
