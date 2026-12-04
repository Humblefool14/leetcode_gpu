// ad_tu_toff -- byte offset of 4-byte texel (i, j) in a plane of width w, 32-bit wrap (combinational).
// Spec: spec/gpu/tu/ad_tu_toff.md.  Model: tumodel.toff.
//   linear: (j * r + i) * 4, r = w rounded up to a multiple of 2^ra (TEX_ROW)
//   tiled:  ((j / 4) * ceil(w / 4) + i / 4) * 64 + ((j % 4) * 4 + i % 4) * 4   (4 x 4 tiles of 64 bytes)
// Mutation: MUT_TU_TILE_SWAP.
module ad_tu_toff (                                                                                             // module header: parameters, then ports
    input  wire [15:0] i,                          // column
    input  wire [15:0] j,                          // row
    input  wire [15:0] w,                          // the level's width in texels (>= 1)
    input  wire        tl,                         // 4 x 4 tiled layout
    input  wire [1:0]  ra,                         // linear rows: w rounded up to 2^ra texels
    output wire [31:0] off                         // byte offset in the plane
);
    wire [16:0] am  = (17'd1 << ra) - 17'd1;       // 2^ra - 1
    wire [16:0] r   = ({1'b0, w} + am) & ~am;      // the row pitch in texels (17 bits: 65535 -> 65536)
    wire [14:0] tw  = w[15:2] + {14'b0, |w[1:0]};  // ceil(w / 4): tiles across
    wire [31:0] lin = ({16'b0, j} * {15'b0, r} + {16'b0, i}) << 2;   // linear: (j r + i) * 4
    wire [31:0] tt  = {18'b0, j[15:2]} * {17'b0, tw} + {18'b0, i[15:2]};   // the tile's index
    wire [31:0] til = {tt[25:0], 6'b0}             // 64 bytes a tile
`ifdef MUT_TU_TILE_SWAP                                                                                         // mutation build only (see the header)
                    | {26'b0, i[1:0], j[1:0], 2'b0};   // mutation: column-major inside the tile
`else
                    | {26'b0, j[1:0], i[1:0], 2'b0};   // the texel inside: ((j%4)*4 + i%4) * 4
`endif
    assign off = tl ? til : lin;                   // by layout
endmodule
