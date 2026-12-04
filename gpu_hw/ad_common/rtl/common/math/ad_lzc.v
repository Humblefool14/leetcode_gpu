// ad_lzc -- leading-zero count and most-significant-set-bit index of a W-bit word (common library),
// combinational.  Added for ad_tu (the LOD's log2 and the filter's fp32 rounding); usable by any block
// that normalizes an integer (fp conversion, priority from the top).
//   lzc  = number of zeros above the highest set bit (W when in == 0)
//   msb  = index of the highest set bit (0 when in == 0)
//   zero = (in == 0)
// Mutation: MUT_LZC_OFF1 reports msb one too high (must fail formal/ad_lzc).
module ad_lzc #(
    parameter W  = 32,                         // operand width (>= 1)
    parameter OW = $clog2(W + 1)               // width of lzc (holds 0..W)
) (
    input  wire [W-1:0]  in,                   // operand
    output reg  [OW-1:0] lzc,                  // leading zeros (W for in == 0)
    output reg  [OW-1:0] msb,                  // index of the highest set bit (0 for in == 0)
    output wire          zero                  // in == 0
);
    integer i;                                 // loop index of the scan
    assign zero = ~|in;                        // no bit set
    always @(*) begin                          // scan from bit 0 up: the last set bit seen is the msb
        msb = {OW{1'b0}};                      // default for in == 0
        for (i = 0; i < W; i = i + 1)          // every bit position, low to high
            if (in[i]) msb = i[OW-1:0];        // a higher set bit overrides a lower one
`ifdef MUT_LZC_OFF1
        if (!zero) msb = msb + 1'b1;           // mutation: msb one too high
`endif
        lzc = zero ? W[OW-1:0]                 // all zeros: W leading zeros
                   : (W[OW-1:0] - 1'b1 - msb); // else the positions above the msb
    end
endmodule
