// tb_ad_tu_filter -- ad_tu_filter against tumodel.Filter.
// Stimulus sim/vec/filter_in.txt (the passes with the model's texels; random gaps), expected quads
// sim/vec/tu_exp.txt (tag, last, the 16 words, in order), random tr_ready.  Prints PASS ad_tu_filter.
`timescale 1ns/1ps
module tb_ad_tu_filter;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;
    reg          tc_valid = 0; wire tc_ready;
    reg  [511:0] tc_texels; reg [127:0] tc_wts, tc_value; reg [15:0] tc_tag; reg [3:0] tc_mask;
    reg  [18:0]  tc_ctl; reg tc_last;
    wire         idle, tr_valid, tr_last; reg tr_ready = 0; wire [15:0] tr_tag; wire [511:0] tr_data;
    ad_tu_filter dut (.clk(clk), .rst_n(rst_n), .tc_valid(tc_valid), .tc_ready(tc_ready), .tc_texels(tc_texels),
                      .tc_wts(tc_wts), .tc_tag(tc_tag), .tc_mask(tc_mask), .tc_ctl(tc_ctl), .tc_value(tc_value),
                      .tc_last(tc_last), .idle(idle), .tr_valid(tr_valid), .tr_ready(tr_ready), .tr_tag(tr_tag),
                      .tr_data(tr_data), .tr_last(tr_last));
    integer fe, errs = 0, nq = 0, rc2, w;
    reg [15:0] x_tag; reg x_last; reg [511:0] x_data;
    always @(posedge clk) begin
        tr_ready <= ($urandom % 3) != 0;
        if (rst_n && tr_valid && tr_ready) begin
            rc2 = $fscanf(fe, "%h %h %h\n", x_tag, x_last, x_data);
            if (rc2 != 3 || tr_tag !== x_tag || tr_last !== x_last || tr_data !== x_data) begin
                errs = errs + 1;
                if (errs <= 5) begin
                    $display("MISMATCH ad_tu_filter quad %0d tag %h (exp %h)", nq, tr_tag, x_tag);
                    for (w = 0; w < 16; w = w + 1)
                        if (tr_data[32*w +: 32] !== x_data[32*w +: 32])
                            $display("  word %0d got %h exp %h", w, tr_data[32*w +: 32], x_data[32*w +: 32]);
                end
            end
            nq = nq + 1;
        end
    end
    integer fi, rc, gap;
    reg [511:0] tx; reg [127:0] wt, vl; reg [15:0] tg; reg [3:0] ms; reg [18:0] ct; reg la;
    initial begin
        fi = $fopen("sim/vec/filter_in.txt", "r");
        fe = $fopen("sim/vec/tu_exp.txt", "r");
        if (fi == 0 || fe == 0) begin $display("FAIL ad_tu_filter: no vectors"); $finish; end
        repeat (4) @(posedge clk);
        #1 rst_n = 1;
        while (!$feof(fi)) begin
            rc = $fscanf(fi, "%h %h %h %h %h %h %h\n", tx, wt, tg, ms, ct, vl, la);
            if (rc != 7) break;
            gap = ($urandom % 4 == 0) ? $urandom % 3 : 0;
            repeat (gap) @(posedge clk);
            #1 tc_valid = 1; tc_texels = tx; tc_wts = wt; tc_tag = tg; tc_mask = ms; tc_ctl = ct; tc_value = vl; tc_last = la;
            @(posedge clk); while (!tc_ready) @(posedge clk);
            #1 tc_valid = 0;
        end
        @(posedge clk); while (!idle) @(posedge clk);
        repeat (4) @(posedge clk);
        rc = $fscanf(fe, "%h", tg);
        if (errs == 0 && nq > 0 && rc != 1) $display("PASS ad_tu_filter (%0d quads)", nq);
        else $display("FAIL ad_tu_filter (%0d mismatches of %0d quads%s)", errs, nq, rc == 1 ? ", quads missing" : "");
        $finish;
    end
endmodule
