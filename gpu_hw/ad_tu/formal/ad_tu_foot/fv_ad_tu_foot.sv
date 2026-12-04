// fv_ad_tu_foot: with coordinates in ad_tu_tcrd's proven ranges:
//   the integer wrap's precondition holds for every index fed to ad_tu_wrap (i0, i1, j0, j1, k in [-9, p + 7])
//   border texels only with clamp to border, never for texf; nearest: the four slots are texel 0 and the
//   weights 0; bilinear: {fv, fu} are the low bytes of (cv - 128, cu - 128); fw only for 3D linear (not gather)
//   and then the low byte of cw - 128.  Sizes below 2^8 for the solver.
module fv_ad_tu_foot (input wire [1:0] op, input wire gather, is3d, tiled, lin, input wire [1:0] ra, input wire p0,
                      input wire [1:0] mu, mv, mw, input wire [11:0] off, input wire [31:0] x, y, z,
                      input wire [30:0] cu, cv, cw, input wire [15:0] wl, hl, dl, input wire [31:0] lbase, plane);
    wire [127:0] addr; wire [3:0] bord; wire [15:0] fuv; wire [7:0] fw;
    ad_tu_foot dut (.op(op), .gather(gather), .is3d(is3d), .tiled(tiled), .lin(lin), .ra(ra), .p0(p0),
                    .mu(mu), .mv(mv), .mw(mw), .off(off), .x(x), .y(y), .z(z), .cu(cu), .cv(cv), .cw(cw),
                    .wl(wl), .hl(hl), .dl(dl), .lbase(lbase), .plane(plane), .addr(addr), .bord(bord), .fuv(fuv), .fw(fw));
    wire signed [30:0] su = cu, sv = cv, sw = cw;
    wire signed [31:0] W = {8'b0, wl, 8'b0}, H = {8'b0, hl, 8'b0}, D = {8'b0, dl, 8'b0};
    wire bl = lin && op != 2'd2;
    wire sl = bl && !gather && is3d;
    wire signed [30:0] au = su - (bl ? 31'sd128 : 31'sd0), av = sv - (bl ? 31'sd128 : 31'sd0), aw = sw - (sl ? 31'sd128 : 31'sd0);
    wire signed [23:0] i0 = (au >>> 8) + $signed(off[3:0]), j0 = (av >>> 8) + $signed(off[7:4]);
    wire signed [23:0] k0 = (aw >>> 8) + $signed(off[11:8]) + $signed({23'b0, sl & p0});
    // v and v + 1 (the bilinear neighbour, n1 = 1) inside the window; the slice has no neighbour (n1 = 0: its
    // second-slice + 1 is already in k0)
    function automatic inwin(input signed [23:0] v, input [1:0] m, input [15:0] n, input n1);
        reg signed [25:0] p; begin p = (m == 2'd1) ? 2 * n : n; inwin = (m >= 2'd2) || (v >= -9 && v + $signed({1'b0, n1}) <= p + 7); end
    endfunction
    function automatic range(input signed [31:0] c, input [1:0] m, input signed [31:0] S);
        range = (m == 2'd0) ? (c >= 0 && c < S) : (m == 2'd1) ? (c >= 0 && c < 2 * S) : (c >= -16 * S && c <= 17 * S);
    endfunction
    always @(*) begin
        assume (wl != 0 && hl != 0 && dl != 0 && wl < 16'd256 && hl < 16'd256 && dl < 16'd256);
        assume (range(su, mu, W) && range(sv, mv, H));
        assume (is3d ? range(sw, mw, D) : cw == 0);
        assume (!gather || (op == 2'd0 && lin));
        if (op != 2'd2) begin
            assert (inwin(i0, mu, wl, 1'b1) && inwin(j0, mv, hl, 1'b1));
            if (is3d) assert (inwin(k0, mw, dl, 1'b0));
        end
        if (op == 2'd2 || (mu != 2'd3 && mv != 2'd3 && (!is3d || mw != 2'd3))) assert (bord == 4'd0);
        if (!bl) begin
            assert (addr[31:0] == addr[63:32] && addr[31:0] == addr[95:64] && addr[31:0] == addr[127:96]);
            assert (fuv == 16'd0);
            assert (bord == {4{bord[0]}});
        end else
            assert (fuv == {av[7:0], au[7:0]});
        assert (fw == (sl ? aw[7:0] : 8'd0));
    end
endmodule
