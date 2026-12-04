// fv_ad_tu_toff: the offsets are characterized by their differences, written without the RTL's product:
//   both layouts: off(0, 0) = 0
//   linear: off(i + 1, j) - off(i, j) = 4,  off(i, j + 1) - off(i, j) = 4 r  (r: w rounded up to 2^ra, as
//           ((w >> ra) + (low bits != 0)) << ra)
//   tiled:  off[5:0] = {j % 4, i % 4, 00},  off(i + 4, j) - off(i, j) = 64,  off(i, j + 4) - off(i, j) = 64 ceil(w/4)
// which fix off(i, j) for every i, j by induction.  The row-step properties (a difference of two products)
// are checked for power-of-two pitches (r, ceil(w/4)), where the product is a shift a solver can reason about;
// the general pitch is covered by simulation (sim/vec/ad_tu_toff.txt).  i, j, w < 2^8.
module fv_ad_tu_toff (input wire [15:0] i, input wire [15:0] j, input wire [15:0] w, input wire tl, input wire [1:0] ra);
    wire [31:0] o00, oij, oi1, oj1, oi4, oj4;
    ad_tu_toff u00 (.i(16'd0), .j(16'd0), .w(w), .tl(tl), .ra(ra), .off(o00));
    ad_tu_toff uij (.i(i), .j(j), .w(w), .tl(tl), .ra(ra), .off(oij));
    ad_tu_toff ui1 (.i(i + 16'd1), .j(j), .w(w), .tl(tl), .ra(ra), .off(oi1));
    ad_tu_toff uj1 (.i(i), .j(j + 16'd1), .w(w), .tl(tl), .ra(ra), .off(oj1));
    ad_tu_toff ui4 (.i(i + 16'd4), .j(j), .w(w), .tl(tl), .ra(ra), .off(oi4));
    ad_tu_toff uj4 (.i(i), .j(j + 16'd4), .w(w), .tl(tl), .ra(ra), .off(oj4));
    wire [16:0] r  = ({1'b0, w >> ra} + {16'b0, (w & ((16'd1 << ra) - 16'd1)) != 16'd0}) << ra;
    wire [16:0] tw = ({1'b0, w} + 17'd3) >> 2;
    always @(*) begin
        assume (i < 16'd256 && j < 16'd256 && w < 16'd256 && w != 0);
        assert (o00 == 32'd0);
        if (!tl) begin
            assert (oi1 - oij == 32'd4);
            if ((r & (r - 17'd1)) == 0) assert (oj1 - oij == {13'b0, r, 2'b0});
        end else begin
            assert (oij[5:0] == {j[1:0], i[1:0], 2'b0});
            assert (oi4 - oij == 32'd64);
            if ((tw & (tw - 17'd1)) == 0) assert (oj4 - oij == {9'b0, tw, 6'b0});
        end
    end
endmodule
