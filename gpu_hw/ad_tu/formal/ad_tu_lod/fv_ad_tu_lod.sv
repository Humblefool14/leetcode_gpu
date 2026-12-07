// fv_ad_tu_lod: range, symmetry and the log2 property of the size:
//   !en or equal lanes -> -32768;  else -4096 <= lam <= 8446
//   swapping lanes 1 and 2 changes nothing
//   doubling the size adds exactly 256 (one level) when the axis has a difference
module fv_ad_tu_lod (input wire [95:0] a, input wire [15:0] size, input wire en);
    wire [16:0] l0, l1, l2;
    ad_tu_lod u0 (.a(a), .size(size), .en(en), .lam(l0));
    ad_tu_lod u1 (.a({a[63:32], a[95:64], a[31:0]}), .size(size), .en(en), .lam(l1));
    ad_tu_lod u2 (.a(a), .size({size[14:0], 1'b0}), .en(en), .lam(l2));
    wire signed [16:0] s0 = l0, s2 = l2;
    always @(*) begin
        assume (size != 16'd0 && !size[15]);
        assert (l0 == l1);
        if (!en || (a[31:0] == a[63:32] && a[31:0] == a[95:64])) assert (l0 == 17'h18000);
        if (l0 != 17'h18000) begin
            assert (s0 >= -17'sd4096 && s0 <= 17'sd8446);
            assert (s2 == s0 + 17'sd256);
        end
    end
endmodule
