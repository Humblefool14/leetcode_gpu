// Formal harness: binds an arithmetic reference model + property set to ad_fp_rounding.
// Purely combinational DUT -> depth-1 BMC with unconstrained inputs is a full proof.
module ad_fp_rounding_fv #(parameter int W = 24, parameter bit CHECK_NO_OVF = 0) (
  input logic [W-1:0] v, input logic s, input logic [1:0] rs,
  input logic [2:0] m, input logic es
);
  logic [W-1:0] out; logic so, ez, ru;
  ad_fp_rounding #(.DAT_WIDTH(W)) dut (.abs_value_i(v), .sign_i(s), .round_sticky_bits_i(rs),
    .rnd_mode_i(m), .effective_subtraction_i(es),
    .abs_rounded_o(out), .sign_o(so), .exact_zero_o(ez), .round_up_o(ru));

  // ---------- Reference: exact magnitude in quarter-ULP units, rounded by distance ----------
  localparam int X = W + 3;
  logic [X-1:0] x4, lo4, hi4, d_lo, d_hi;   // exact, truncated, truncated+1ULP (all *4)
  logic [W:0]   lo, hi, ref_mag;            // unwrapped (W+1 bits)
  logic inexact, pick_hi;
  always_comb begin
    x4  = {v, 2'b00} + X'(rs[1]) * 2 + X'(rs[0]);   // S stands for (0,0.5) ULP strictly
    lo  = {1'b0, v};               hi  = {1'b0, v} + 1'b1;
    lo4 = {lo, 2'b00};             hi4 = {hi, 2'b00};
    d_lo = x4 - lo4;               d_hi = hi4 - x4;
    inexact = (x4 != lo4);
    case (m)
      3'd0: pick_hi = (d_hi < d_lo) || ((d_hi == d_lo) && lo[0]);  // RNE: nearest, tie -> even
      3'd1: pick_hi = 1'b0;                                        // RTZ
      3'd2: pick_hi = inexact &&  s;                               // RDN: toward -inf
      3'd3: pick_hi = inexact && !s;                               // RUP: toward +inf
      3'd4: pick_hi = (d_hi <= d_lo);                              // RMM: nearest, tie -> away
      default: pick_hi = 1'b0;
    endcase
    ref_mag = pick_hi ? hi : lo;
  end

  always_comb begin
    // F1 functional equivalence with reference for every legal mode
    if (m <= 3'd4) begin
      assert (out == ref_mag[W-1:0]);
      assert (ru  == pick_hi);
    end
    // F2 increment only when inexact; at most one ULP
    assert (!ru || (rs != 2'b00));
    assert (out == v || out == v + W'(1));
    // F3 RTZ and reserved modes (5,6,7 incl. DYN) never modify the value
    if (m == 3'd1 || m > 3'd4) assert (!ru);
    // F4 directed modes bound the exact value on the correct side
    if (m == 3'd2 && !s && m <= 4) assert (!ru);   // RDN, positive: magnitude never grows
    if (m == 3'd3 &&  s)           assert (!ru);   // RUP, negative: magnitude never grows
    // F5 RNE tie: result is even (when it doesn't wrap)
    if (m == 3'd0 && rs == 2'b10 && !(v == '1)) assert (out[0] == 1'b0);
    // F6 exact-zero and sign (IEEE 754-2019 sec. 6.3)
    assert (ez == ((v == '0) && (rs == 2'b00)));
    if (ez && es)  assert (so == (m == 3'd2));
    if (ez && !es) assert (so == s);
    if (!ez)       assert (so == s);
    // F7 (opt-in) magnitude never wraps on round-up -> expected to FAIL, shows the carry-out gap
    if (CHECK_NO_OVF) assert (!(ru && out == '0));
    // Covers: reachability of each interesting case
    cover (m == 3'd0 && rs == 2'b10 && ru);
    cover (m == 3'd4 && rs == 2'b10 && ru);
    cover (ez && es && so);
    cover (ru && v == '1);
  end
endmodule
