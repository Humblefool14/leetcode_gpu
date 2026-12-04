// fv_ad_tu_plane: the plane is a multiple of 64; tiled it is ceil(w_l/4) ceil(h_l/4) 64 exactly; linear it
// is the 64-rounding of 4 r_l h_l with r_l and the level sizes written another way (w_l = w >> l, or 1 when
// that is 0, as an OR; r_l by division of the rounded-up sum), for power-of-two sizes (the products are then
// shifts a solver can reason about; general sizes: simulation).  1 x 1 at any level gives 64.
module fv_ad_tu_plane (input wire [31:0] sz, input wire tiled, input wire [1:0] ra, input wire [3:0] l);
    wire [31:0] plane;
    ad_tu_plane dut (.sz(sz), .tiled(tiled), .ra(ra), .l(l), .plane(plane));
    wire [15:0] w0 = sz[15:0] | {15'b0, sz[15:0] == 0};
    wire [15:0] h0 = sz[31:16] | {15'b0, sz[31:16] == 0};
    wire [15:0] wl = (w0 >> l) | {15'b0, (w0 >> l) == 0};
    wire [15:0] hl = (h0 >> l) | {15'b0, (h0 >> l) == 0};
    wire [16:0] rl = (({1'b0, wl} + (17'd1 << ra) - 17'd1) >> ra) << ra;
    wire [31:0] lin = {15'b0, rl} * {16'b0, hl} * 32'd4;
    wire [31:0] til = (({16'b0, wl} + 32'd3) / 32'd4) * (({16'b0, hl} + 32'd3) / 32'd4) * 32'd64;
    always @(*) begin
        assume ((w0 & (w0 - 16'd1)) == 0 && (h0 & (h0 - 16'd1)) == 0);
        assert (plane[5:0] == 6'd0);
        if (tiled) assert (plane == til);
        else assert (plane == ((lin + 32'd63) & ~32'd63));
        if (sz == 32'd0 || sz == 32'h0001_0001) assert (plane == 32'd64);
    end
endmodule
