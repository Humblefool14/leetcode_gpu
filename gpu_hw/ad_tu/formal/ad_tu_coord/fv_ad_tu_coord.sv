// fv_ad_tu_coord: equal to a reference written another way (64-bit arithmetic shift of the signed significand;
// the modulo as the low bits of the two's complement value; huge values by the exponent).  All inputs.
module fv_ad_tu_coord (input wire [31:0] f, input wire [1:0] mode);
    wire [29:0] c;
    ad_tu_coord dut (.f(f), .mode(mode), .c(c));
    wire [7:0] e = f[30:23];
    wire signed [63:0] v = f[31] ? -$signed({40'b0, 1'b1, f[22:0]}) : $signed({40'b0, 1'b1, f[22:0]});
    wire signed [9:0] k = $signed({2'b0, e}) - 10'sd126;
    wire [9:0] nk = -k;
    wire big = (k >= 10'sd32);                     // |t| >= 2^55: low 25 bits 0, beyond every clamp
    reg signed [63:0] t; reg [29:0] ref;
    always @(*) begin
        t = (k >= 0) ? (v <<< k[4:0]) : (nk >= 10'd40) ? (f[31] ? -64'sd1 : 64'sd0) : (v >>> nk[5:0]);
        if (e == 8'd0 || (e == 8'hFF && f[22:0] != 0)) ref = 30'd0;
        else if (mode == 2'd0) ref = big ? 30'd0 : {6'b0, t[23:0]};
        else if (mode == 2'd1) ref = big ? 30'd0 : {5'b0, t[24:0]};
        else if (big) ref = f[31] ? -30'sd268435456 : 30'sd285212672;
        else if (t > 64'sd285212672) ref = 30'sd285212672;
        else if (t < -64'sd268435456) ref = -30'sd268435456;
        else ref = t[29:0];
        assert (c == ref);
    end
endmodule
