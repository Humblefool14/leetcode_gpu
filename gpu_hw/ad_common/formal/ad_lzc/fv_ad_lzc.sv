// fv_ad_lzc: msb and lzc equal a reference written another way (shift left until the top bit is set),
// and the defining properties hold: in >> msb == 1 for a non-zero word, zero <=> in == 0.
module fv_ad_lzc #(parameter W = 32, parameter OW = $clog2(W + 1)) (input wire [W-1:0] in);
    wire [OW-1:0] lzc, msb; wire zero;
    ad_lzc #(.W(W)) dut (.in(in), .lzc(lzc), .msb(msb), .zero(zero));
    reg [W-1:0] x; reg [OW-1:0] r; integer i;
    always @(*) begin                          // r = number of left shifts until bit W-1 is set
        x = in; r = 0;
        for (i = 0; i < W; i = i + 1) if (!x[W-1]) begin x = x << 1; r = r + 1'b1; end
    end
    always @(*) begin
        assert (lzc == r);
        assert (zero == (in == 0));
        if (in != 0) begin
            assert ((in >> msb) == 1);
            assert (msb == W - 1 - r);
        end else
            assert (msb == 0);
    end
endmodule
