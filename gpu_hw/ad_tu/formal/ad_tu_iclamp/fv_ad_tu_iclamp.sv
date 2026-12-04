// fv_ad_tu_iclamp: equal to the signed clamp written with signed comparisons (n >= 1).
module fv_ad_tu_iclamp (input wire [32:0] v, input wire [15:0] n);
    wire [15:0] c;
    ad_tu_iclamp dut (.v(v), .n(n), .c(c));
    wire signed [32:0] vs = v;
    always @(*) begin
        assume (n != 16'd0);
        assert (c == ((vs < 0) ? 16'd0 : (vs > $signed({17'b0, n}) - 33'sd1) ? n - 16'd1 : v[15:0]));
    end
endmodule
