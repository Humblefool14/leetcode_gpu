// tb_ad_tu -- the whole texture unit against tumodel.tu_quad, on ad_amb_rom (random accept and latency,
// out-of-order responses; ERR = 1: error responses).  Stimulus sim/vec/tu_in.txt: STATE writes while the TU
// is idle (as the command processor holds SET_REG while TU_BUSY), invalidates, quads with random gaps;
// expected sim/vec/tu_exp.txt: tag, last and the 16 words of every quad in order; random tr_ready.
// Parameters LINE_BYTES / LINE_SHIFT / TC_BYTES from the command line (-G).  Prints PASS ad_tu.
`timescale 1ns/1ps
module tb_ad_tu;
    parameter LINE_BYTES = 32, LINE_SHIFT = 5, TC_BYTES = 8192, ERR = 0;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;
    reg          st_we = 0; reg [9:0] st_idx = 0; reg [31:0] st_wdata = 0; reg inv = 0;
    wire         busy;
    reg          tx_valid = 0; wire tx_ready;
    reg  [7:0]   tx_op; reg [3:0] tx_slot; reg tx_vs; reg [3:0] tx_mask; reg [639:0] tx_coord;
    reg  [11:0]  tx_off; reg [15:0] tx_tag; reg tx_last;
    wire         tr_valid, tr_last; reg tr_ready = 0; wire [15:0] tr_tag; wire [511:0] tr_data;
    wire req_valid, req_ready, req_write, rsp_valid, rsp_write, rsp_error;
    wire [31-LINE_SHIFT:0] req_line; wire [LINE_BYTES-1:0] req_be; wire [LINE_BYTES*8-1:0] req_wdata, rsp_rdata;
    wire [7:0] req_tag, rsp_tag;
    ad_tu #(.LINE_BYTES(LINE_BYTES), .LINE_SHIFT(LINE_SHIFT), .TC_BYTES(TC_BYTES)) dut (
        .clk(clk), .rst_n(rst_n), .st_we(st_we), .st_idx(st_idx), .st_wdata(st_wdata), .inv(inv), .busy(busy),
        .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_op(tx_op), .tx_slot(tx_slot), .tx_vs(tx_vs),
        .tx_mask(tx_mask), .tx_coord(tx_coord), .tx_off(tx_off), .tx_tag(tx_tag), .tx_last(tx_last),
        .tr_valid(tr_valid), .tr_ready(tr_ready), .tr_tag(tr_tag), .tr_data(tr_data), .tr_last(tr_last),
        .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write), .req_line(req_line),
        .req_be(req_be), .req_wdata(req_wdata), .req_tag(req_tag), .rsp_valid(rsp_valid), .rsp_write(rsp_write),
        .rsp_tag(rsp_tag), .rsp_rdata(rsp_rdata), .rsp_error(rsp_error));
    ad_amb_rom #(.LINE_BYTES(LINE_BYTES), .LINE_SHIFT(LINE_SHIFT), .ERR(ERR)) mem (
        .clk(clk), .rst_n(rst_n), .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write),
        .req_line(req_line), .req_be(req_be), .req_wdata(req_wdata), .req_tag(req_tag), .rsp_valid(rsp_valid),
        .rsp_write(rsp_write), .rsp_tag(rsp_tag), .rsp_rdata(rsp_rdata), .rsp_error(rsp_error));
    integer fe, errs = 0, nq = 0, rc2, w, cyc = 0;
    reg [15:0] x_tag; reg x_last; reg [511:0] x_data;
    always @(posedge clk) begin
        cyc <= cyc + 1;
        tr_ready <= ($urandom % 3) != 0;
        if (rst_n && tr_valid && tr_ready) begin
            rc2 = $fscanf(fe, "%h %h %h\n", x_tag, x_last, x_data);
            if (rc2 != 3 || tr_tag !== x_tag || tr_last !== x_last || tr_data !== x_data) begin
                errs = errs + 1;
                if (errs <= 5) begin
                    $display("MISMATCH ad_tu quad %0d tag %h (exp %h)", nq, tr_tag, x_tag);
                    for (w = 0; w < 16; w = w + 1)
                        if (tr_data[32*w +: 32] !== x_data[32*w +: 32])
                            $display("  word %0d got %h exp %h", w, tr_data[32*w +: 32], x_data[32*w +: 32]);
                end
            end
            nq = nq + 1;
        end
    end
    integer fi, code, rc, gap, c0;
    reg [31:0] a, b;
    reg [7:0] op; reg [3:0] sl, ms; reg vs, la; reg [11:0] of; reg [15:0] tg; reg [639:0] co;
    initial begin
        fi = $fopen("sim/vec/tu_in.txt", "r");
        fe = $fopen("sim/vec/tu_exp.txt", "r");
        if (fi == 0 || fe == 0) begin $display("FAIL ad_tu: no vectors"); $finish; end
        repeat (4) @(posedge clk);
        #1 rst_n = 1;
        while (!$feof(fi)) begin
            rc = $fscanf(fi, "%d", code);
            if (rc != 1) break;
            if (code == 0) begin                                   // STATE write (the TU is idle)
                rc = $fscanf(fi, "%h %h\n", a, b);
                @(posedge clk); #1 st_we = 1; st_idx = a[9:0]; st_wdata = b;
                @(posedge clk); #1 st_we = 0;
            end else if (code == 2) begin                          // wait until idle
                rc = $fscanf(fi, "\n");
                @(posedge clk); while (busy) @(posedge clk);
            end else if (code == 3) begin                          // invalidate the texture cache
                rc = $fscanf(fi, "\n");
                @(posedge clk); #1 inv = 1; @(posedge clk); #1 inv = 0;
            end else begin                                         // a quad
                rc = $fscanf(fi, "%h %h %h %h %h %h %h %h\n", op, sl, vs, ms, of, tg, la, co);
                gap = ($urandom % 3 == 0) ? $urandom % 4 : 0;
                repeat (gap) @(posedge clk);
                #1 tx_valid = 1; tx_op = op; tx_slot = sl; tx_vs = vs; tx_mask = ms; tx_off = of;
                tx_tag = tg; tx_last = la; tx_coord = co;
                @(posedge clk); while (!tx_ready) @(posedge clk);
                #1 tx_valid = 0;
            end
        end
        c0 = cyc;
        @(posedge clk); while (busy) @(posedge clk);
        repeat (4) @(posedge clk);
        rc = $fscanf(fe, "%h", tg);
        if (errs == 0 && nq > 0 && rc != 1)
            $display("PASS ad_tu (%0d quads, LINE_BYTES %0d, %0d line reads, up to %0d outstanding, %0d cycles)",
                     nq, LINE_BYTES, mem.n_reads, mem.max_out, cyc);
        else $display("FAIL ad_tu (%0d mismatches of %0d quads%s)", errs, nq, rc == 1 ? ", quads missing" : "");
        $finish;
    end
endmodule
