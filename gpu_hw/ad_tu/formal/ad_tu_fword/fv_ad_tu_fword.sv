// fv_ad_tu_fword: masked lanes give 0; texsz gives (value, 0, 0, 0); a depth texel (D, 0, 0, 1.0) with D32F
// passed through; a colour channel with A = 0 or A = 255 x 2^32 gives 0.0 or 1.0; texqlod of 0 gives 0.0.
module fv_ad_tu_fword (input wire [159:0] i_a, input wire [127:0] i_lt, input wire [31:0] i_vw,
                       input wire [18:0] i_ctl, input wire i_mk);
    wire [127:0] o;
    ad_tu_fword dut (.i_a(i_a), .i_lt(i_lt), .i_vw(i_vw), .i_ctl(i_ctl), .i_mk(i_mk), .o_res(o));
    wire nof = i_ctl[2], depth = i_ctl[8], gather = i_ctl[13], qlod = i_ctl[16];
    always @(*) begin
        if (!i_mk) assert (o == 128'd0);
        if (i_mk && nof && !qlod) assert (o == {96'd0, i_vw});
        if (i_mk && nof && qlod && i_vw == 0) assert (o == 128'd0);
        if (i_mk && !nof && depth && !gather) begin
            assert (o[127:96] == 32'h3F80_0000 && o[95:32] == 64'd0);
            if (i_ctl[1]) assert (o[31:0] == i_lt[31:0]);
        end
        if (i_mk && !nof && !depth && !gather && i_a[39:0] == 40'd0) assert (o[31:0] == 32'd0);
        if (i_mk && !nof && !depth && !gather && i_a[39:0] == 40'hFF_0000_0000) assert (o[31:0] == 32'h3F80_0000);
    end
endmodule
