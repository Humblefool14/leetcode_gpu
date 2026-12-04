// ad_tu_tcrd -- a lane's texel coordinates with 8 fraction bits (stage A of ad_tu_addr; combinational).
// Spec: spec/gpu/tu/ad_tu_tcrd.md.  Model: the cu, cv, cw lines of tumodel.quad_addr.
//   normalized: (ad_tu_coord(x) * size) >> 16 (floor);  unnormalized: ad_tu_unnorm(x);  w only for 3D.
// Mutation: MUT_TU_TCRD_SHIFT.
module ad_tu_tcrd (                                                                                             // module header: parameters, then ports
    input  wire [31:0] cw0,                        // lane word 0: u
    input  wire [31:0] cw1,                        // lane word 1: v
    input  wire [31:0] cw4,                        // lane word 4: w (3D)
    input  wire [1:0]  mu,                         // address mode u
    input  wire [1:0]  mv,                         // address mode v
    input  wire [1:0]  mw,                         // address mode w
    input  wire [15:0] wl,                         // the level's width
    input  wire [15:0] hl,                         // height
    input  wire [15:0] dl,                         // depth (3D)
    input  wire        is3d,                       // 3D image
    input  wire        unn,                        // unnormalized coordinates
    output wire [30:0] cu,                         // signed texel coordinate u, 8 fraction bits
    output wire [30:0] cv,                         // v
    output wire [30:0] cw                          // w (0 unless 3D)
);
    wire [29:0] nu, nv, nw;                        // normalized coordinates, 24 fraction bits
    ad_tu_coord u_cu (.f(cw0), .mode(mu), .c(nu)); // u                                                         // u_cu ad_tu_coord: f, mode, c
    ad_tu_coord u_cv (.f(cw1), .mode(mv), .c(nv)); // v                                                         // u_cv ad_tu_coord: f, mode, c
    ad_tu_coord u_cw (.f(cw4), .mode(mw), .c(nw)); // w                                                         // u_cw ad_tu_coord: f, mode, c
    wire [29:0] uu, uv;                            // unnormalized coordinates, 8 fraction bits
    ad_tu_unnorm u_uu (.f(cw0), .c(uu));           // u                                                         // u_uu ad_tu_unnorm: f, c
    ad_tu_unnorm u_uv (.f(cw1), .c(uv));           // v                                                         // u_uv ad_tu_unnorm: f, c
    wire signed [46:0] pu = $signed(nu) * $signed({1'b0, wl});   // u * width: 24 fraction bits
    wire signed [46:0] pv = $signed(nv) * $signed({1'b0, hl});   // v * height
    wire signed [46:0] pw = $signed(nw) * $signed({1'b0, dl});   // w * depth
`ifdef MUT_TU_TCRD_SHIFT                                                                                        // mutation build only (see the header)
    wire signed [46:0] su = pu >>> 15;             // mutation: one fraction bit too many
`else
    wire signed [46:0] su = pu >>> 16;             // floor to 8 fraction bits
`endif
    wire signed [46:0] sv = pv >>> 16;             // floor
    wire signed [46:0] sw = pw >>> 16;             // floor
    assign cu = unn  ? {uu[29], uu} : su[30:0];    // unnormalized: floor(u * 256) directly
    assign cv = unn  ? {uv[29], uv} : sv[30:0];    // likewise v
    assign cw = is3d ? sw[30:0] : 31'd0;           // the slice coordinate of a 3D image
endmodule
