// ad_tu_plane -- P_l: the bytes of one plane of level l of an image of 4-byte texels, rounded up to a
// multiple of 64 (32-bit wrap; combinational).  Spec: spec/gpu/tu/ad_tu_plane.md.  Model: tumodel.plane.
//   linear: r_l * h_l * 4 (r_l = w_l rounded up to 2^ra);  tiled: ceil(w_l/4) * ceil(h_l/4) * 64
// Mutation: MUT_TU_PITCHOFF ignores ra (packed rows); the ad_tu_desc / ad_tu tests must catch it.
module ad_tu_plane (                                                                                            // module header: parameters, then ports
    input  wire [31:0] sz,                         // TEX_SIZE: w [15:0], h [31:16] (0 reads as 1)
    input  wire        tiled,                      // 4 x 4 tiled layout
    input  wire [1:0]  ra,                         // TEX_ROW (0 for tiled slots)
    input  wire [3:0]  l,                          // the level
    output wire [31:0] plane                       // bytes, a multiple of 64
);
    wire [15:0] w0  = (sz[15:0]  == 16'd0) ? 16'd1 : sz[15:0];    // level 0's width
    wire [15:0] h0  = (sz[31:16] == 16'd0) ? 16'd1 : sz[31:16];   // level 0's height
    wire [15:0] ws  = w0 >> l;                     // w >> l
    wire [15:0] hs  = h0 >> l;                     // h >> l
    wire [15:0] wl  = (ws == 16'd0) ? 16'd1 : ws;  // w_l = max(1, w >> l)
    wire [15:0] hl  = (hs == 16'd0) ? 16'd1 : hs;  // h_l = max(1, h >> l)
`ifdef MUT_TU_PITCHOFF                                                                                          // mutation build only (see the header)
    wire [1:0]  rr  = 2'd0;                        // mutation: rows not rounded up
`else
    wire [1:0]  rr  = ra;                          // the row rounding
`endif
    wire [16:0] am  = (17'd1 << rr) - 17'd1;       // 2^ra - 1
    wire [16:0] r   = ({1'b0, wl} + am) & ~am;     // the row pitch in texels
    wire [14:0] tw  = wl[15:2] + {14'b0, |wl[1:0]};    // tiles across
    wire [14:0] th  = hl[15:2] + {14'b0, |hl[1:0]};    // tiles down
    wire [31:0] lin = ({15'b0, r} * {16'b0, hl}) << 2;  // linear bytes (exact below 2^32, else wraps)
    wire [31:0] til = ({17'b0, tw} * {17'b0, th}) << 6; // tiled bytes (already a multiple of 64)
    wire [31:0] raw = tiled ? til : lin;           // by layout
    assign plane = (raw + 32'd63) & 32'hFFFF_FFC0; // rounded up to 64 bytes
endmodule
