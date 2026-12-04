// fv_ad_tu_addr (NSLOT 2): the pass protocol of a quad.
//   a quad is taken only in IDLE with the offsets stable; the pass on ta_* holds until taken; a quad has
//   1 to 4 passes, the first with ta_ctl[5] = 0 and slice / level bits 0, the later ones with ta_ctl[5] = 1;
//   the pass sequence is (0,0) [(1,0)] [(0,1) [(1,1)]]; ta_ctl[4] says whether another follows (busy after
//   it, IDLE after the last); every pass carries the quad's tag, mask and last; the next pass is on ta_*
//   within 2 cycles of the previous one's handshake (3 after the quad is taken).
// Environment: STATE writes only while idle (the command processor holds SET_REG while TU_BUSY).
module fv_ad_tu_addr #(parameter NSLOT = 2) (input wire clk);
    (* anyseq *) reg rst_n, st_we, tx_valid, ta_ready, tx_vs, tx_last;
    (* anyseq *) reg [9:0] st_idx; (* anyseq *) reg [31:0] st_wdata; (* anyseq *) reg [7:0] tx_op;
    (* anyseq *) reg [3:0] tx_slot, tx_mask; (* anyseq *) reg [639:0] tx_coord; (* anyseq *) reg [11:0] tx_off;
    (* anyseq *) reg [15:0] tx_tag;
    wire desc_busy, busy, tx_ready, ta_valid, ta_last; wire [511:0] ta_addr; wire [15:0] ta_bord, ta_tag;
    wire [127:0] ta_wts, ta_value; wire [3:0] ta_mask; wire [18:0] ta_ctl;
    ad_tu_addr #(.NSLOT(NSLOT)) dut (.clk(clk), .rst_n(rst_n), .st_we(st_we), .st_idx(st_idx), .st_wdata(st_wdata),
        .desc_busy(desc_busy), .busy(busy), .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_op(tx_op),
        .tx_slot(tx_slot), .tx_vs(tx_vs), .tx_mask(tx_mask), .tx_coord(tx_coord), .tx_off(tx_off), .tx_tag(tx_tag),
        .tx_last(tx_last), .ta_valid(ta_valid), .ta_ready(ta_ready), .ta_addr(ta_addr), .ta_bord(ta_bord),
        .ta_wts(ta_wts), .ta_tag(ta_tag), .ta_mask(ta_mask), .ta_ctl(ta_ctl), .ta_value(ta_value), .ta_last(ta_last));
    reg init = 1'b1, inq; reg [2:0] cnt, wait_c; reg [15:0] h_tag; reg [3:0] h_mask; reg h_last;
    reg [1:0] prev;                                // the previous pass's {level, slice} bits
    reg [511:0] p_addr; reg [18:0] p_ctl; reg p_hold;
    wire acc = tx_valid && tx_ready, hs = ta_valid && ta_ready;
    always @(*) begin
        if (init) assume (!rst_n);
        if (rst_n) assume (!st_we || (!busy && !tx_valid));
        if (rst_n && !init) begin
            if (tx_ready) assert (!busy && !desc_busy && !ta_valid);
            if (p_hold) assert (ta_valid && ta_addr == p_addr && ta_ctl == p_ctl);
            assert (cnt <= 3'd4);
            assert (inq == busy);
            if (ta_valid) begin
                assert (inq);
                assert (ta_ctl[5] == (cnt != 3'd0));
                assert (ta_tag == h_tag && ta_mask == h_mask && ta_last == h_last);
                if (cnt == 3'd0) assert (ta_ctl[18:17] == 2'b00);
                if (cnt != 3'd0) assert ((prev == 2'b00 && (ta_ctl[18:17] == 2'b01 || ta_ctl[18:17] == 2'b10)) ||
                                         (prev == 2'b01 && ta_ctl[18:17] == 2'b10) ||
                                         (prev == 2'b10 && ta_ctl[18:17] == 2'b11));
            end
            if (inq && !ta_valid) assert (wait_c <= 3'd2);
        end
    end
    always @(posedge clk) begin
        init <= 1'b0;
        p_hold <= rst_n && ta_valid && !ta_ready;
        p_addr <= ta_addr; p_ctl <= ta_ctl;
        if (!rst_n) begin inq <= 1'b0; cnt <= 3'd0; wait_c <= 3'd0; prev <= 2'b00; end
        else begin
            if (acc) begin inq <= 1'b1; cnt <= 3'd0; h_tag <= tx_tag; h_mask <= tx_mask; h_last <= tx_last; wait_c <= 3'd0; end
            if (hs) begin
                cnt <= cnt + 3'd1; prev <= ta_ctl[18:17]; wait_c <= 3'd0;
                if (!ta_ctl[4]) inq <= 1'b0;
            end else if (inq && !ta_valid) wait_c <= wait_c + 3'd1;
        end
    end
endmodule
