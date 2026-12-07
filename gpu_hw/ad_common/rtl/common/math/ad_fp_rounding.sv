module ad_fp_rounding #(
  parameter int DAT_WIDTH = 2 // Width of the absolute value, without sign bit
) (
  // Inputs
  input  logic [DAT_WIDTH-1:0] abs_value_i,             // Absolute value without sign
  input  logic                 sign_i,                  // Input sign bit (0 = pos, 1 = neg)
  // Rounding information
  input  logic [1:0]           round_sticky_bits_i,     // Round and sticky bits {R, S}
  input  logic [2:0]           rnd_mode_i,              // RISC-V rounding mode
  input  logic                 effective_subtraction_i, // 1 if operation is effective subtraction
  // Outputs
  output logic [DAT_WIDTH-1:0] abs_rounded_o,           // Rounded absolute value
  output logic                 sign_o,                  // Final output sign bit
  output logic                 exact_zero_o,            // 1 if output is an exact zero
  output logic                 round_up_o               // 1 if magnitude was incremented
);
  localparam logic [2:0] RND_RNE = 3'b000;
  localparam logic [2:0] RND_RTZ = 3'b001;
  localparam logic [2:0] RND_RDN = 3'b010;
  localparam logic [2:0] RND_RUP = 3'b011;
  localparam logic [2:0] RND_RMM = 3'b100;

  logic round_up;

  always_comb begin
    unique case (rnd_mode_i)
      RND_RNE: begin
        case (round_sticky_bits_i)
          2'b00, 2'b01: round_up = 1'b0;
          2'b10:        round_up = abs_value_i[0];
          2'b11:        round_up = 1'b1;
          default:      round_up = 1'b0;
        endcase
      end
      RND_RTZ: round_up = 1'b0;
      RND_RDN: round_up = (|round_sticky_bits_i) && sign_i;
      RND_RUP: round_up = (|round_sticky_bits_i) && ~sign_i;
      RND_RMM: round_up = round_sticky_bits_i[1];
      default: round_up = 1'b0;
    endcase
  end

  assign abs_rounded_o = abs_value_i + DAT_WIDTH'(round_up);
  assign round_up_o    = round_up;
  assign exact_zero_o  = (abs_value_i == '0) && (round_sticky_bits_i == 2'b00);
  assign sign_o = exact_zero_o ? (effective_subtraction_i ? (rnd_mode_i == RND_RDN) : sign_i)
                               : sign_i;
endmodule
