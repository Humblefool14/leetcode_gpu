// fv_ad_tu_wrap: under the address stage's precondition (n >= 1; the periodic modes see i in [-9, p + 7]):
//   repeat:    idx < n and i - idx is a multiple of n
//   mirrored:  idx < n and idx or 2n - 1 - idx is congruent to i modulo 2n (the two are distinct residues,
//              so this fixes idx)
//   clamps:    idx = clamp(i, 0, n - 1); border only for clamp to border outside [0, n)
// The multiples are k * p for the constants k in [-9, 23] (p = 1 with i up to 8 needs k = 8; p >= 1 in general
// needs no more than 23 for i <= p + 7 <= 22 when p = 15, and fewer above).
module fv_ad_tu_wrap (input wire [23:0] i, input wire [15:0] n, input wire [1:0] mode);
    wire [16:0] w;
    ad_tu_wrap dut (.i(i), .n(n), .mode(mode), .w(w));
    wire signed [23:0] is = i;
    wire [15:0] idx = w[15:0];
    wire signed [25:0] p = (mode == 2'd1) ? {9'b0, n, 1'b0} : {10'b0, n};
    function automatic multiple(input signed [25:0] d, input signed [25:0] q);
        integer k; begin multiple = 1'b0; for (k = -9; k <= 23; k = k + 1) if (d == k * q) multiple = 1'b1; end
    endfunction
    always @(*) begin
        assume (n != 16'd0);
        if (mode <= 2'd1) assume ($signed({{2{is[23]}}, is}) >= -26'sd9 && $signed({{2{is[23]}}, is}) <= p + 26'sd7);
        if (mode <= 2'd1) begin
            assert (idx < n);
            assert (!w[16]);
        end
        if (mode == 2'd0) assert (multiple($signed({{2{is[23]}}, is}) - $signed({10'b0, idx}), p));
        if (mode == 2'd1) assert (multiple($signed({{2{is[23]}}, is}) - $signed({10'b0, idx}), p) ||
                                  multiple($signed({{2{is[23]}}, is}) - ($signed({9'b0, n, 1'b0}) - 26'sd1 - $signed({10'b0, idx})), p));
        if (mode >= 2'd2) begin
            assert (idx == (is < 0 ? 16'd0 : (is >= $signed({8'b0, n})) ? n - 16'd1 : i[15:0]));
            assert (w[16] == (mode == 2'd3 && (is < 0 || is >= $signed({8'b0, n}))));
        end
    end
endmodule
