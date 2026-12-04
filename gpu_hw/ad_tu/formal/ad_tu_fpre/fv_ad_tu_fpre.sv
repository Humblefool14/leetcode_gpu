// fv_ad_tu_fpre: the bilinear weights sum to 65536 and are the products of the fractions' complements; without
// bilinear texel 0 has all of it; the pass weight is 65536 for a single pass and at most 65536 otherwise.
module fv_ad_tu_fpre (input wire [31:0] i_wl, input wire i_bil, i_p17, i_p18, i_one);
    wire [67:0] w; wire [16:0] wp;
    ad_tu_fpre dut (.i_wl(i_wl), .i_bil(i_bil), .i_p17(i_p17), .i_p18(i_p18), .i_one(i_one), .o_w(w), .o_wp(wp));
    wire [17:0] sum = w[16:0] + w[33:17] + w[50:34] + w[67:51];
    always @(*) begin
        assert (sum == 18'd65536);
        if (!i_bil) assert (w[16:0] == 17'd65536);
        if (i_bil && i_wl[7:0] == 0 && i_wl[15:8] == 0) assert (w[16:0] == 17'd65536);
        if (i_one) assert (wp == 17'd65536);
        assert (wp <= 17'd65536);
        if (!i_one && !i_p17 && !i_p18 && i_wl[31:16] == 0) assert (wp == 17'd65536);
    end
endmodule
