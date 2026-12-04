// tb_ad_tu_addr -- ad_tu_addr (with ad_tu_desc) against tumodel.quad_addr.
// Stimulus sim/vec/tu_in.txt (STATE writes, quads; random gaps), expected passes sim/vec/addr_exp.txt
// (every ta_* field of every pass, in order), random ta_ready.  Prints PASS ad_tu_addr.
`timescale 1ns/1ps
module tb_ad_tu_addr;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;
    reg          st_we = 0; reg [9:0] st_idx = 0; reg [31:0] st_wdata = 0;
    reg          tx_valid = 0; wire tx_ready;
    reg  [7:0]   tx_op; reg [3:0] tx_slot; reg tx_vs; reg [3:0] tx_mask; reg [639:0] tx_coord;
    reg  [11:0]  tx_off; reg [15:0] tx_tag; reg tx_last;
    wire         ta_valid; reg ta_ready = 0;
    wire [511:0] ta_addr; wire [15:0] ta_bord, ta_tag; wire [127:0] ta_wts, ta_value;
    wire [3:0]   ta_mask; wire [18:0] ta_ctl; wire ta_last, desc_busy, busy;
    ad_tu_addr dut (.clk(clk), .rst_n(rst_n), .st_we(st_we), .st_idx(st_idx), .st_wdata(st_wdata),
                    .desc_busy(desc_busy), .busy(busy), .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_op(tx_op),
                    .tx_slot(tx_slot), .tx_vs(tx_vs), .tx_mask(tx_mask), .tx_coord(tx_coord), .tx_off(tx_off),
                    .tx_tag(tx_tag), .tx_last(tx_last), .ta_valid(ta_valid), .ta_ready(ta_ready),
                    .ta_addr(ta_addr), .ta_bord(ta_bord), .ta_wts(ta_wts), .ta_tag(ta_tag), .ta_mask(ta_mask),
                    .ta_ctl(ta_ctl), .ta_value(ta_value), .ta_last(ta_last));
    // ---------------- checker ----------------
    integer fe, errs = 0, npass = 0, rc2;
    reg [511:0] x_addr; reg [15:0] x_bord, x_tag; reg [127:0] x_wts, x_value; reg [3:0] x_mask;
    reg [18:0] x_ctl; reg x_last;
    always @(posedge clk) begin
        ta_ready <= ($urandom % 4) != 0;
        if (rst_n && ta_valid && ta_ready) begin
            rc2 = $fscanf(fe, "%h %h %h %h %h %h %h %h\n", x_addr, x_bord, x_wts, x_tag, x_mask, x_ctl, x_value, x_last);
            if (rc2 != 8 || ta_addr !== x_addr || ta_bord !== x_bord || ta_wts !== x_wts || ta_tag !== x_tag ||
                ta_mask !== x_mask || ta_ctl !== x_ctl || ta_value !== x_value || ta_last !== x_last) begin
                errs = errs + 1;
                if (errs <= 5) begin
                    $display("MISMATCH ad_tu_addr pass %0d (tag %h)", npass, ta_tag);
                    if (ta_ctl !== x_ctl) $display("  ctl   got %h exp %h", ta_ctl, x_ctl);
                    if (ta_addr !== x_addr) $display("  addr  got %h\n        exp %h", ta_addr, x_addr);
                    if (ta_bord !== x_bord) $display("  bord  got %h exp %h", ta_bord, x_bord);
                    if (ta_wts !== x_wts) $display("  wts   got %h\n        exp %h", ta_wts, x_wts);
                    if (ta_value !== x_value) $display("  value got %h\n        exp %h", ta_value, x_value);
                end
            end
            npass = npass + 1;
        end
    end
    // ---------------- driver ----------------
    integer fi, code, rc, gap;
    reg [31:0] a, b;
    reg [7:0] op; reg [3:0] sl, ms; reg vs, la; reg [11:0] of; reg [15:0] tg; reg [639:0] co;
    initial begin
        fi = $fopen("sim/vec/tu_in.txt", "r");
        fe = $fopen("sim/vec/addr_exp.txt", "r");
        if (fi == 0 || fe == 0) begin $display("FAIL ad_tu_addr: no vectors"); $finish; end
        repeat (4) @(posedge clk);
        #1 rst_n = 1;
        while (!$feof(fi)) begin
            rc = $fscanf(fi, "%d", code);
            if (rc != 1) break;
            if (code == 0) begin                                   // STATE write
                rc = $fscanf(fi, "%h %h\n", a, b);
                @(posedge clk); #1 st_we = 1; st_idx = a[9:0]; st_wdata = b;
                @(posedge clk); #1 st_we = 0;
            end else if (code == 2) begin                          // wait idle
                rc = $fscanf(fi, "\n");
                @(posedge clk); while (busy || ta_valid) @(posedge clk);
            end else if (code == 3) begin                          // invalidate: not this block's
                rc = $fscanf(fi, "\n");
            end else begin                                         // a quad
                rc = $fscanf(fi, "%h %h %h %h %h %h %h %h\n", op, sl, vs, ms, of, tg, la, co);
                gap = $urandom % 3;
                repeat (gap) @(posedge clk);
                #1 tx_valid = 1; tx_op = op; tx_slot = sl; tx_vs = vs; tx_mask = ms; tx_off = of;
                tx_tag = tg; tx_last = la; tx_coord = co;
                @(posedge clk); while (!tx_ready) @(posedge clk);
                #1 tx_valid = 0;
            end
        end
        @(posedge clk); while (busy || ta_valid) @(posedge clk);
        repeat (4) @(posedge clk);
        rc = $fscanf(fe, "%h", a);
        if (errs == 0 && npass > 0 && rc != 1) $display("PASS ad_tu_addr (%0d passes)", npass);
        else $display("FAIL ad_tu_addr (%0d mismatches of %0d passes%s)", errs, npass, rc == 1 ? ", passes missing" : "");
        $finish;
    end
endmodule
