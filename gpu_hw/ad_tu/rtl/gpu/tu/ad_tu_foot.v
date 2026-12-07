// ad_tu_foot -- one lane's footprint, weights and the four slots' byte addresses (stage B of
// ad_tu_addr; combinational).  Spec: spec/gpu/tu/ad_tu_foot.md.  Model: tumodel.foot.
// Children: 5 x ad_tu_wrap (i0, i1, j0, j1, k), 3 x ad_tu_iclamp (texf), 4 x ad_tu_toff (the slots).
//   nearest  i = (cu >> 8) + du                        (j, v alike; texels 0-3 all texel (i, j))
//   bilinear a = cu - 128, i0 = (a >> 8) + du, i1 = i0 + 1, fu = a & 255 (j, v alike)
//            texels 0-3 = (i0, j0), (i1, j0), (i0, j1), (i1, j1)
//   3D       slice nearest (cw >> 8) + dw, or (linear, not gather) ((cw - 128) >> 8) + dw + p0, fw = low 8
//   texf     i = clamp(x + du, 0, w_l - 1), j and k alike; no wrap, no border
//   address  lbase + k * plane + toff(i, j);  border = any wrapped index outside (clamp to border)
// Mutation: MUT_TU_FOOT_NOHALF.
module ad_tu_foot (                                                                                             // module header: parameters, then ports
    input  wire [1:0]   op,                        // 0 texl, 1 texb, 2 texf, 3 texsz
    input  wire         gather,                    // gather: the slice of a 3D image is nearest
    input  wire         is3d,                      // 3D image
    input  wire         tiled,                     // 4 x 4 tiled layout
    input  wire         lin,                       // bilinear (and linear in depth for 3D)
    input  wire [1:0]   ra,                        // linear rows rounded up to 2^ra texels
    input  wire         p0,                        // the pass's second slice
    input  wire [1:0]   mu,                        // address mode u
    input  wire [1:0]   mv,                        // address mode v
    input  wire [1:0]   mw,                        // address mode w
    input  wire [11:0]  off,                       // texel offsets {dw, dv, du}, signed 4 bits each
    input  wire [31:0]  x,                         // texf: integer x (word 0)
    input  wire [31:0]  y,                         // texf: integer y (word 1)
    input  wire [31:0]  z,                         // texf: integer z of a 3D image (word 4)
    input  wire [30:0]  cu,                        // texel coordinate u, 8 fraction bits, signed
    input  wire [30:0]  cv,                        // v
    input  wire [30:0]  cw,                        // w (3D)
    input  wire [15:0]  wl,                        // the level's width
    input  wire [15:0]  hl,                        // height
    input  wire [15:0]  dl,                        // depth
    input  wire [31:0]  lbase,                     // the level base (BASE + layer * stride + O_level)
    input  wire [31:0]  plane,                     // the level's plane in bytes (one slice)
    output wire [127:0] addr,                      // slots 0-3: byte address, slot 0 in [31:0]
    output wire [3:0]   bord,                      // slots 0-3: border texel
    output wire [15:0]  fuv,                       // {fv, fu}
    output wire [7:0]   fw                         // the slice weight (3D linear), else 0
);
    wire signed [3:0] du = off[3:0];               // texel offset u
    wire signed [3:0] dv = off[7:4];               // v
    wire signed [3:0] dw = off[11:8];              // w
    wire        texf = (op == 2'd2);               // integer coordinates
    wire        bl   = lin && !texf;               // bilinear footprint
    // --- the integer coordinates: bilinear subtracts half a texel first ---
`ifdef MUT_TU_FOOT_NOHALF                                                                                       // mutation build only (see the header)
    wire signed [30:0] au = $signed(cu);                             // mutation: no half-texel shift
`else
    wire signed [30:0] au = $signed(cu) - (bl ? 31'sd128 : 31'sd0);   // cu (- 128)
`endif
    wire signed [30:0] av = $signed(cv) - (bl ? 31'sd128 : 31'sd0);   // cv (- 128)
    wire signed [23:0] i0 = (au >>> 8) + du;                // (a >> 8) + du (24 bits suffice)
    wire signed [23:0] j0 = (av >>> 8) + dv;                         // (b >> 8) + dv
    wire signed [23:0] i1 = i0 + 24'sd1;                             // the right neighbour
    wire signed [23:0] j1 = j0 + 24'sd1;                             // the lower neighbour
    // --- the slice ---
    wire        sl   = bl && !gather && is3d;      // linear in depth
    wire signed [30:0] aw = $signed(cw) - (sl ? 31'sd128 : 31'sd0);  // cw (- 128)
    wire signed [23:0] k0 = (aw >>> 8) + dw + $signed({23'b0, sl & p0});   // + 1 in second-slice passes
    // --- wrap each index by its mode ---
    wire [16:0] wi0, wi1, wj0, wj1, wk;            // {border, index}
    ad_tu_wrap u_wi0 (.i(i0), .n(wl), .mode(mu), .w(wi0));                                                      // u_wi0 ad_tu_wrap: i, n, mode, w
    ad_tu_wrap u_wi1 (.i(i1), .n(wl), .mode(mu), .w(wi1));                                                      // u_wi1 ad_tu_wrap: i, n, mode, w
    ad_tu_wrap u_wj0 (.i(j0), .n(hl), .mode(mv), .w(wj0));                                                      // u_wj0 ad_tu_wrap: i, n, mode, w
    ad_tu_wrap u_wj1 (.i(j1), .n(hl), .mode(mv), .w(wj1));                                                      // u_wj1 ad_tu_wrap: i, n, mode, w
    ad_tu_wrap u_wk  (.i(k0), .n(dl), .mode(mw), .w(wk));                                                       // u_wk ad_tu_wrap: i, n, mode, w
    // --- texf: clamp the integer coordinates plus offsets into the level ---
    wire [15:0] fi, fj, fk;                        // clamped
    ad_tu_iclamp u_ci (.v({x[31], x} + {{29{du[3]}}, du}), .n(wl), .c(fi));                                     // u_ci ad_tu_iclamp: v, n, c
    ad_tu_iclamp u_cj (.v({y[31], y} + {{29{dv[3]}}, dv}), .n(hl), .c(fj));                                     // u_cj ad_tu_iclamp: v, n, c
    ad_tu_iclamp u_ck (.v({z[31], z} + {{29{dw[3]}}, dw}), .n(dl), .c(fk));                                     // u_ck ad_tu_iclamp: v, n, c
    // --- the indexes the slots use ---
    wire [15:0] ia  = texf ? fi : wi0[15:0];       // column of texels 0 and 2
    wire [15:0] ib  = bl   ? wi1[15:0] : ia;       // column of texels 1 and 3 (nearest: texel 0's)
    wire [15:0] ja  = texf ? fj : wj0[15:0];       // row of texels 0 and 1
    wire [15:0] jb  = bl   ? wj1[15:0] : ja;       // row of texels 2 and 3
    wire [15:0] kk  = !is3d ? 16'd0 : texf ? fk : wk[15:0];   // the slice
    wire        ba  = !texf && wi0[16];            // border bits (texf never)
    wire        bb  = bl ? wi1[16] : ba;                                                                        // border of column i1
    wire        bja = !texf && wj0[16];                                                                         // border of row j0
    wire        bjb = bl ? wj1[16] : bja;                                                                       // border of row j1
    wire        bk  = is3d && !texf && wk[16];                                                                  // border of the slice
    // --- addresses: the slice's plane, then the texel in the plane ---
    wire [31:0] sbase = lbase + kk * plane;        // the slice's base (32-bit wrap)
    wire [31:0] o0, o1, o2, o3;                    // texel offsets in the plane
    ad_tu_toff u_t0 (.i(ia), .j(ja), .w(wl), .tl(tiled), .ra(ra), .off(o0));   // (i0, j0)                      // u_t0 ad_tu_toff: i, j, w, tl, ra, off
    ad_tu_toff u_t1 (.i(ib), .j(ja), .w(wl), .tl(tiled), .ra(ra), .off(o1));   // (i1, j0)                      // u_t1 ad_tu_toff: i, j, w, tl, ra, off
    ad_tu_toff u_t2 (.i(ia), .j(jb), .w(wl), .tl(tiled), .ra(ra), .off(o2));   // (i0, j1)                      // u_t2 ad_tu_toff: i, j, w, tl, ra, off
    ad_tu_toff u_t3 (.i(ib), .j(jb), .w(wl), .tl(tiled), .ra(ra), .off(o3));   // (i1, j1)                      // u_t3 ad_tu_toff: i, j, w, tl, ra, off
    assign addr = {sbase + o3, sbase + o2, sbase + o1, sbase + o0};            // slot 0 lowest
    assign bord = {bb | bjb | bk, ba | bjb | bk, bb | bja | bk, ba | bja | bk};                                 // a slot is a border texel when any of its indexes is
    assign fuv  = bl ? {av[7:0], au[7:0]} : 16'd0; // the bilinear fractions
    assign fw   = sl ? aw[7:0] : 8'd0;             // the slice fraction
endmodule
