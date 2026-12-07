// tb_ad_tu_cache -- ad_tu_cache (with ad_tu_mshr) against tumodel.cache_texels, on ad_amb_rom (random
// accept and latency, out-of-order responses; +err: error responses).  Stimulus sim/vec/cache_in.txt (the
// passes of the address stage), expected sim/vec/cache_exp.txt (texels and every passed-through field).
// A second sweep (+small) is run by scripts with TC_BYTES = 256 to force evictions.  Prints PASS ad_tu_cache.
`timescale 1ns/1ps
module tb_ad_tu_cache;
    parameter LINE_BYTES = 32, LINE_SHIFT = 5, TC_BYTES = 8192, ERR = 0;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;
    reg          inv = 0, ta_valid = 0; wire ta_ready, busy;
    reg  [511:0] ta_addr; reg [127:0] ta_wts, ta_value; reg [15:0] ta_tag, ta_bord; reg [3:0] ta_mask;
    reg  [18:0]  ta_ctl; reg ta_last;
    wire         tc_valid; reg tc_ready = 0;
    wire [511:0] tc_texels; wire [127:0] tc_wts, tc_value; wire [15:0] tc_tag, tc_bord; wire [3:0] tc_mask;
    wire [18:0]  tc_ctl; wire tc_last;
    wire req_valid, req_ready, req_write, rsp_valid, rsp_write, rsp_error;
    wire [31-LINE_SHIFT:0] req_line; wire [LINE_BYTES-1:0] req_be; wire [LINE_BYTES*8-1:0] req_wdata, rsp_rdata;
    wire [7:0] req_tag, rsp_tag;
    ad_tu_cache #(.LINE_BYTES(LINE_BYTES), .LINE_SHIFT(LINE_SHIFT), .TC_BYTES(TC_BYTES)) dut (
        .clk(clk), .rst_n(rst_n), .inv(inv), .busy(busy), .ta_valid(ta_valid), .ta_ready(ta_ready),
        .ta_addr(ta_addr), .ta_wts(ta_wts), .ta_tag(ta_tag), .ta_mask(ta_mask), .ta_bord(ta_bord),
        .ta_ctl(ta_ctl), .ta_value(ta_value), .ta_last(ta_last), .tc_valid(tc_valid), .tc_ready(tc_ready),
        .tc_texels(tc_texels), .tc_wts(tc_wts), .tc_tag(tc_tag), .tc_mask(tc_mask), .tc_bord(tc_bord),
        .tc_ctl(tc_ctl), .tc_value(tc_value), .tc_last(tc_last), .req_valid(req_valid), .req_ready(req_ready),
        .req_write(req_write), .req_line(req_line), .req_be(req_be), .req_wdata(req_wdata), .req_tag(req_tag),
        .rsp_valid(rsp_valid), .rsp_write(rsp_write), .rsp_tag(rsp_tag), .rsp_rdata(rsp_rdata), .rsp_error(rsp_error));
    ad_amb_rom #(.LINE_BYTES(LINE_BYTES), .LINE_SHIFT(LINE_SHIFT), .ERR(ERR)) mem (
        .clk(clk), .rst_n(rst_n), .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write),
        .req_line(req_line), .req_be(req_be), .req_wdata(req_wdata), .req_tag(req_tag), .rsp_valid(rsp_valid),
        .rsp_write(rsp_write), .rsp_tag(rsp_tag), .rsp_rdata(rsp_rdata), .rsp_error(rsp_error));
    integer fe, errs = 0, np = 0, rc2, s;
    reg [511:0] x_tx; reg [127:0] x_wts, x_val; reg [15:0] x_tag, x_bord; reg [3:0] x_mask; reg [18:0] x_ctl; reg x_last;
    always @(posedge clk) begin
        tc_ready <= ($urandom % 3) != 0;
        if (rst_n && tc_valid && tc_ready) begin
            rc2 = $fscanf(fe, "%h %h %h %h %h %h %h %h\n", x_tx, x_wts, x_tag, x_mask, x_bord, x_ctl, x_val, x_last);
            if (rc2 != 8 || tc_texels !== x_tx || tc_wts !== x_wts || tc_tag !== x_tag || tc_mask !== x_mask ||
                tc_bord !== x_bord || tc_ctl !== x_ctl || tc_value !== x_val || tc_last !== x_last) begin
                errs = errs + 1;
                if (errs <= 5) begin
                    $display("MISMATCH ad_tu_cache pass %0d tag %h", np, tc_tag);
                    for (s = 0; s < 16; s = s + 1)
                        if (tc_texels[32*s +: 32] !== x_tx[32*s +: 32])
                            $display("  slot %0d got %h exp %h", s, tc_texels[32*s +: 32], x_tx[32*s +: 32]);
                end
            end
            np = np + 1;
        end
    end
    integer fi, rc, gap;
    reg [511:0] ad; reg [127:0] wt, vl; reg [15:0] bd, tg; reg [3:0] ms; reg [18:0] ct; reg la;
    initial begin
        fi = $fopen("sim/vec/cache_in.txt", "r");
        fe = $fopen("sim/vec/cache_exp.txt", "r");
        if (fi == 0 || fe == 0) begin $display("FAIL ad_tu_cache: no vectors"); $finish; end
        repeat (4) @(posedge clk);
        #1 rst_n = 1;
        while (!$feof(fi)) begin
            rc = $fscanf(fi, "%h %h %h %h %h %h %h %h\n", ad, bd, wt, tg, ms, ct, vl, la);
            if (rc != 8) break;
            gap = ($urandom % 4 == 0) ? $urandom % 5 : 0;
            repeat (gap) @(posedge clk);
            if ($urandom % 200 == 0) begin                 // an invalidate between passes
                @(posedge clk); while (busy) @(posedge clk);
                #1 inv = 1; @(posedge clk); #1 inv = 0;
            end
            #1 ta_valid = 1; ta_addr = ad; ta_bord = bd; ta_wts = wt; ta_tag = tg; ta_mask = ms; ta_ctl = ct;
            ta_value = vl; ta_last = la;
            @(posedge clk); while (!ta_ready) @(posedge clk);
            #1 ta_valid = 0;
        end
        @(posedge clk); while (busy) @(posedge clk);
        repeat (4) @(posedge clk);
        rc = $fscanf(fe, "%h", tg);
        if (errs == 0 && np > 0 && rc != 1)
            $display("PASS ad_tu_cache (%0d passes, %0d line reads, up to %0d outstanding)", np, mem.n_reads, mem.max_out);
        else $display("FAIL ad_tu_cache (%0d mismatches of %0d passes%s)", errs, np, rc == 1 ? ", passes missing" : "");
        $finish;
    end
endmodule
