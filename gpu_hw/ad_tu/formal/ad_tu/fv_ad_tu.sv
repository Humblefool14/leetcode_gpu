// fv_ad_tu (NSLOT 1: the offsets of one slot take 13 cycles after reset, so quads enter early in the bmc; 8-byte lines, a 64-byte cache, 2 MSHR entries; bmc): quads leave in request order (each
// quad's tag is its number), busy covers every quad not yet returned, the AMB port only reads and holds a
// request (valid, line, tag) until taken (ad_common's ad_amb_client_props).  Memory: answers only the requests in flight, any order and latency, any data.
module fv_ad_tu (input wire clk);
    localparam LB = 8, LS = 3;
    (* anyseq *) reg rst_n, st_we, inv, tx_valid, tr_ready, req_ready, rsp_valid, rsp_error, tx_vs, tx_last;
    (* anyseq *) reg [9:0] st_idx; (* anyseq *) reg [31:0] st_wdata; (* anyseq *) reg [7:0] tx_op, rsp_tag;
    (* anyseq *) reg [3:0] tx_slot, tx_mask; (* anyseq *) reg [639:0] tx_coord; (* anyseq *) reg [11:0] tx_off;
    (* anyseq *) reg [LB*8-1:0] rsp_rdata;
    wire busy, tx_ready, tr_valid, tr_last, req_valid, req_write; wire [15:0] tr_tag; wire [511:0] tr_data;
    wire [31-LS:0] req_line; wire [LB-1:0] req_be; wire [LB*8-1:0] req_wdata; wire [7:0] req_tag;
    reg [15:0] nin, nout;
    ad_tu #(.LINE_BYTES(LB), .LINE_SHIFT(LS), .TC_BYTES(64), .NMSHR(2), .NSLOT(1)) dut (
        .clk(clk), .rst_n(rst_n), .st_we(st_we), .st_idx(st_idx), .st_wdata(st_wdata), .inv(inv), .busy(busy),
        .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_op(tx_op), .tx_slot(tx_slot), .tx_vs(tx_vs), .tx_mask(tx_mask),
        .tx_coord(tx_coord), .tx_off(tx_off), .tx_tag(nin), .tx_last(tx_last), .tr_valid(tr_valid),
        .tr_ready(tr_ready), .tr_tag(tr_tag), .tr_data(tr_data), .tr_last(tr_last), .req_valid(req_valid),
        .req_ready(req_ready), .req_write(req_write), .req_line(req_line), .req_be(req_be), .req_wdata(req_wdata),
        .req_tag(req_tag), .rsp_valid(rsp_valid), .rsp_write(1'b0), .rsp_tag(rsp_tag), .rsp_rdata(rsp_rdata),
        .rsp_error(rsp_error));
    reg init = 1'b1; reg [1:0] ov;
    wire [4:0] amb_out_unused;                     // the AMB client properties (ad_common)
    ad_amb_client_props #(.LINE_BYTES(LB), .LINE_W(32 - LS)) u_amb (.clk(clk), .rst_n(rst_n), .req_valid(req_valid),
        .req_ready(req_ready), .req_write(req_write), .req_line(req_line), .req_be(req_be), .req_wdata(req_wdata),
        .req_tag(req_tag), .rsp_valid(rsp_valid), .outstanding(amb_out_unused));
    always @(*) begin
        if (init) assume (!rst_n);
        if (rst_n) assume (!st_we || (!busy && !tx_valid));
        if (rst_n) assume (!rsp_valid || (rsp_tag < 2 && ov[rsp_tag[0]]));
        if (rst_n && !init) begin
            if (tr_valid) assert (tr_tag == nout && busy);
            assert (nout <= nin);
            if (nout != nin) assert (busy);
            assert (!req_write);
        end
    end
    always @(posedge clk) begin
        init <= 1'b0;
        if (!rst_n) begin nin <= 0; nout <= 0; ov <= 0; end
        else begin
            if (tx_valid && tx_ready) nin <= nin + 16'd1;
            if (tr_valid && tr_ready) nout <= nout + 16'd1;
            if (rsp_valid) ov[rsp_tag[0]] <= 1'b0;
            if (req_valid && req_ready) ov[req_tag[0]] <= 1'b1;
        end
    end
endmodule
