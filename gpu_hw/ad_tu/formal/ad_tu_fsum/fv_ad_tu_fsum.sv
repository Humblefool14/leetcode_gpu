// fv_ad_tu_fsum: with weights that sum to 65536 (as ad_tu_fpre's) a constant channel b gives R = 65536 b
// (filtering a constant gives the constant; b a power of two or 0, so b x w is a shift: other bytes by
// simulation), and a later pass adds its R x W to the sum it is given (any inputs).
module fv_ad_tu_fsum (input wire [7:0] b, input wire [31:0] by, input wire [67:0] w, input wire [16:0] wp,
                      input wire [39:0] al);
    wire [39:0] r1, ra, r0;
    ad_tu_fsum uc (.i_by({4{b}}), .i_w(w), .i_wp(17'd1), .i_al(al), .i_acc(1'b0), .o_rr(r1));
    ad_tu_fsum ua (.i_by(by), .i_w(w), .i_wp(wp), .i_al(al), .i_acc(1'b1), .o_rr(ra));
    ad_tu_fsum u0 (.i_by(by), .i_w(w), .i_wp(wp), .i_al(al), .i_acc(1'b0), .o_rr(r0));
    always @(*) begin
        assume ({3'b0, w[16:0]} + w[33:17] + w[50:34] + w[67:51] == 20'd65536);   // (20 bits: no wrap)
        assume (wp <= 17'd65536);
        assume ((b & (b - 8'd1)) == 0);
        assert (r1 == {16'b0, b, 16'b0});
        assert (ra == al + r0);
    end
endmodule
