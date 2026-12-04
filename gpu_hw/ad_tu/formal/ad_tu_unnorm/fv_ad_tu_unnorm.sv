// fv_ad_tu_unnorm: the result is the proven ad_tu_fx32 (sh = 8) clamped to [-2^28, 2^28], and always inside it.
module fv_ad_tu_unnorm (input wire [31:0] f);
    wire [29:0] c; wire [31:0] x;
    ad_tu_unnorm dut (.f(f), .c(c));
    ad_tu_fx32 ref_fx (.f(f), .sh(5'd8), .q(x));
    wire signed [31:0] xs = x; wire signed [29:0] cs = c;
    always @(*) begin
        assert (cs >= -30'sh1000_0000 && cs <= 30'sh1000_0000);
        if (xs >= -32'sh1000_0000 && xs <= 32'sh1000_0000) assert ($signed({{2{c[29]}}, c}) == xs);
        else assert (c == (xs[31] ? 30'h3000_0000 : 30'h1000_0000));
    end
endmodule
