// fv_ad_tu_fx32: equal to a reference written another way: the signed significand shifted arithmetically in
// 64 bits (an arithmetic right shift floors negative values, where the RTL adds the sticky), saturation by
// comparison.  Every input (2^37) is covered.
module fv_ad_tu_fx32 (input wire [31:0] f, input wire [4:0] sh);
    wire [31:0] q;
    ad_tu_fx32 dut (.f(f), .sh(sh), .q(q));
    wire [7:0] e = f[30:23];
    wire signed [63:0] v = f[31] ? -$signed({40'b0, 1'b1, f[22:0]}) : $signed({40'b0, 1'b1, f[22:0]});
    wire signed [10:0] k = $signed({3'b0, e}) - 11'sd150 + $signed({6'b0, sh});
    wire [10:0] nk = -k;
    reg  signed [63:0] r; reg [31:0] ref;
    always @(*) begin
        r = (k >= 0) ? (v <<< k[2:0]) : (nk >= 11'd40) ? (f[31] ? -64'sd1 : 64'sd0) : (v >>> nk[5:0]);
        if (e == 8'd0 || (e == 8'hFF && f[22:0] != 0)) ref = 32'd0;
        else if (k >= 11'sd8) ref = f[31] ? 32'h8000_0000 : 32'h7FFF_FFFF;
        else ref = r[31:0];
        assert (q == ref);
    end
endmodule
