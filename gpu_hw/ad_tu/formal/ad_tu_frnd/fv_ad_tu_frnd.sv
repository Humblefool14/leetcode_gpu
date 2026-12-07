// fv_ad_tu_frnd: exactness and monotonicity, which together make the rounding faithful (a value between two
// consecutive fp32 values goes to one of them); ties to even and nearest-ness are checked by simulation
// (every UNORM8 byte, D24 ends and samples, random sums: sim/tb).
//   p < 2^24 (exact): the result is p's own significand and exponent
//   p1 <= p2 (same scale, positive) -> f(p1) <= f(p2) as integers (the fp32 order of positive values)
//   p = 0 -> +0; the sign bit is i_neg otherwise
module fv_ad_tu_frnd (input wire [47:0] q1, q2, input wire [6:0] sh, input wire neg);
    wire [79:0] p1 = {32'b0, q1}, p2 = {32'b0, q2};   // 48-bit operands: every rounding case, and constants
                                                       // the solver propagates (the 80-bit width only adds zeros)
    wire [31:0] f1, f2;
    ad_tu_frnd u1 (.i_p(p1), .i_sh(sh), .i_neg(neg), .o_f(f1));
    ad_tu_frnd u2 (.i_p(p2), .i_sh(sh), .i_neg(1'b0), .o_f(f2));
    reg [6:0] n; integer k; reg [23:0] man; reg [8:0] ex;
    always @(*) begin
        n = 0; for (k = 0; k < 48; k = k + 1) if (p1[k]) n = k;
        man = p1[23:0] << (7'd23 - n);
        ex = {2'b0, n} + 9'd127 - {2'b0, sh};
        assume (sh >= 7'd8 && sh <= 7'd72);        // the callers' scales: exponents stay normal
        if (p1 == 0) assert (f1 == 32'd0);
        else assert (f1[31] == neg);
        if (p1 != 0 && p1 < 80'h100_0000) assert (f1 == {neg, ex[7:0], man[22:0]});
        if (!neg && p1 <= p2) assert (f1 <= f2);
    end
endmodule
