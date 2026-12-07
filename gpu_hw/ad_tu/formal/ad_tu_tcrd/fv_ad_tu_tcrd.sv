// fv_ad_tu_tcrd: the ranges the footprint's integer wrap relies on (ad_tu_wrap's precondition):
//   repeat 0 <= cu < 256 w_l;  mirrored repeat 0 <= cu < 512 w_l;  clamps -16 * 256 w_l <= cu <= 17 * 256 w_l
// (v and the 3D w alike), unnormalized coordinates come from ad_tu_unnorm, and w is 0 unless 3D.
// Level sizes are powers of two below 2^8 (the products are then shifts; general sizes: simulation).
module fv_ad_tu_tcrd (input wire [31:0] cw0, cw1, cw4, input wire [1:0] mu, mv, mw,
                      input wire [15:0] wl, hl, dl, input wire is3d, unn);
    wire [30:0] cu, cv, cw; wire [29:0] un;
    ad_tu_tcrd dut (.cw0(cw0), .cw1(cw1), .cw4(cw4), .mu(mu), .mv(mv), .mw(mw), .wl(wl), .hl(hl), .dl(dl),
                    .is3d(is3d), .unn(unn), .cu(cu), .cv(cv), .cw(cw));
    ad_tu_unnorm ref_un (.f(cw0), .c(un));
    wire signed [30:0] su = cu, sw = cw;
    wire signed [30:0] W = $signed({7'b0, wl, 8'b0}), D = $signed({7'b0, dl, 8'b0});
    always @(*) begin
        assume (wl != 0 && hl != 0 && dl != 0 && wl < 16'd256 && hl < 16'd256 && dl < 16'd256);
        assume ((wl & (wl - 16'd1)) == 0 && (hl & (hl - 16'd1)) == 0 && (dl & (dl - 16'd1)) == 0);
        if (unn) assert (cu == {un[29], un});
        if (!unn && mu == 2'd0) assert (su >= 0 && su < W);
        if (!unn && mu == 2'd1) assert (su >= 0 && su < 2 * W);
        if (!unn && mu >= 2'd2) assert (su >= -16 * W && su <= 17 * W);
        if (!is3d) assert (cw == 31'd0);
        if (is3d && mw == 2'd0) assert (sw >= 0 && sw < D);
        if (is3d && mw == 2'd1) assert (sw >= 0 && sw < 2 * D);
    end
endmodule
