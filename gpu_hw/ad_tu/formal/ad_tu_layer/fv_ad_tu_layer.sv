// fv_ad_tu_layer: equal to a reference written another way: round to nearest even as
// (m + 2^(k-1) - 1 + bit k of m) >> k, then the clamp.  All inputs.
module fv_ad_tu_layer (input wire [31:0] f, input wire [15:0] cnt);
    wire [15:0] l;
    ad_tu_layer dut (.f(f), .cnt(cnt), .l(l));
    wire [7:0] e = f[30:23]; wire [23:0] m = {1'b1, f[22:0]}; wire [24:0] m25 = {1'b0, m};
    wire [15:0] top = ((cnt == 0) ? 16'd1 : cnt) - 16'd1;
    wire signed [9:0] k = 10'sd150 - $signed({2'b0, e});
    reg [24:0] r; reg [15:0] ref;
    always @(*) begin
        r = 25'd0;
        if (k >= 1 && k <= 24) r = ({1'b0, m} + (25'd1 << (k - 1)) - 25'd1 + {24'b0, m25[k[4:0]]}) >> k;
        if (f[31] || e == 8'd0 || (e == 8'hFF && f[22:0] != 0)) ref = 16'd0;
        else if (k <= 0) ref = top;
        else ref = (r > {9'b0, top}) ? top : r[15:0];
        assert (l == ref);
    end
endmodule
