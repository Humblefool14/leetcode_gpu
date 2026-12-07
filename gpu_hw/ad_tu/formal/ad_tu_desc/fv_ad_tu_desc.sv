// fv_ad_tu_desc (NSLOT 2, through the AD_FV_DESC observation ports):
//   shadow: the read port returns the words last written to a solver-chosen slot S (rows 0 when tiled)
//   freshness: busy is low only when S's offsets were computed after its last SIZE / IMAGE / ROW write
//              (and after reset): a computation of S that started before a write does not count
//   offsets (bmc task): when idle, O_{L+1} = O_L + P_L for a slot not 3D, and O_0 = 0
// Environment: STATE writes only to the TU range and only while the quad side is idle (any time here).
// The offsets task constrains sizes to powers of two and the view type to non-3D (see FV_OFFSETS).
module fv_ad_tu_desc #(parameter NSLOT = 2) (input wire clk);
    (* anyseq *) reg rst_n, st_we; (* anyseq *) reg [9:0] st_idx; (* anyseq *) reg [31:0] st_wdata;
    (* anyseq *) reg [4:0] rd_slot; (* anyseq *) reg [3:0] L;
    (* anyconst *) reg [4:0] S;
    wire busy, fv_act; wire [4:0] fv_cur; wire [3:0] fv_lv; wire [31:0] fv_mark;
    wire [31:0] b, sz, im, sd, sp, ld; wire [1:0] rw; wire [127:0] loff, pl;
    ad_tu_desc #(.NSLOT(NSLOT)) dut (.clk(clk), .rst_n(rst_n), .st_we(st_we), .st_idx(st_idx), .st_wdata(st_wdata),
        .busy(busy), .rd_slot(rd_slot), .rd_base(b), .rd_size(sz), .rd_image(im), .rd_stride(sd), .rd_samp(sp),
        .rd_lod(ld), .rd_row(rw), .rd_level({4'd0, 4'd0, L + 4'd1, L}), .rd_loff(loff), .rd_plane(pl),
        .fv_act(fv_act), .fv_cur(fv_cur), .fv_lv(fv_lv), .fv_mark(fv_mark));
    // the harness's own STATE decode
    wire frag = st_idx >= 10'h090 && st_idx <= 10'h18F;
    wire vert = st_idx >= 10'h200 && st_idx <= 10'h2FF;
    wire [4:0] ws = frag ? (st_idx - 10'h090) / 16 : 5'd16 + (st_idx - 10'h200) / 16;
    wire [3:0] ww = frag ? (st_idx - 10'h090) % 16 : (st_idx - 10'h200) % 16;
    wire wS = st_we && (frag || vert) && ws == S;
    reg [31:0] sh [0:5]; reg [1:0] shr; reg dirty, fresh, init = 1'b1;
    integer k;
    always @(*) begin
        assume (S < NSLOT);
        if (init) assume (!rst_n);
        if (rst_n && !init) begin
            if (!busy) assert (!dirty);
`ifndef FV_OFFSETS
            // helper invariants (they make the property 1-inductive)
            assume (rd_slot == S);
            if (fresh) assert (fv_act && fv_cur == S);
            if (dirty) assert (fv_mark[S] || fresh || (fv_act && fv_cur == S && fv_lv == 4'd0));
            if (fv_act) assert (fv_lv <= 4'd11 && fv_cur < NSLOT);
`endif
            if (rd_slot == S) begin
                assert (b == sh[0] && sz == sh[1] && im == sh[2] && sd == sh[3] && sp == sh[4] && ld == sh[5]);
                assert (rw == (sh[2][8] ? 2'd0 : shr));
            end
`ifdef FV_OFFSETS
            // (bmc) power-of-two sizes and no 3D view written: the plane products are shifts and D_l = 1, which
            // a solver can unroll; general sizes and 3D depths are covered by simulation
            assume (L <= 4'd11 && rd_slot < NSLOT);
            if (st_we && ww == 4'd1) assume ((st_wdata[15:0] & (st_wdata[15:0] - 16'd1)) == 0 &&
                                             (st_wdata[31:16] & (st_wdata[31:16] - 16'd1)) == 0);
            if (st_we && ww == 4'd2) assume (st_wdata[11:9] != 3'd2);
            if (!busy && im[11:9] != 3'd2) assert (loff[63:32] == loff[31:0] + pl[31:0]);
            if (!busy && L == 0) assert (loff[31:0] == 32'd0);
`endif
        end
    end
    always @(posedge clk) begin
        init <= 1'b0;
        if (!rst_n) begin
            for (k = 0; k < 6; k = k + 1) sh[k] <= 32'd0;
            shr <= 2'd0; dirty <= 1'b1; fresh <= 1'b0;
        end else begin
            if (fv_act && fv_cur == S && fv_lv == 4'd0) fresh <= 1'b1;            // a computation of S starts
            if (fv_act && fv_cur == S && fv_lv == 4'd11) begin fresh <= 1'b0; if (fresh) dirty <= 1'b0; end  // finishes
            if (wS && ww <= 4'd5) sh[ww] <= st_wdata;
            if (wS && ww == 4'd7) shr <= st_wdata[1:0];
            if (wS && (ww == 4'd1 || ww == 4'd2 || ww == 4'd7)) begin dirty <= 1'b1; fresh <= 1'b0; end
        end
    end
endmodule
