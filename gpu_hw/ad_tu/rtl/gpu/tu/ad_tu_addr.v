// ad_tu_addr -- TU addressing: per quad, the descriptor, the level of detail, the passes of mip linear and
// 3D linear filtering, and per pass the 16 texel byte addresses, border bits, weights and control.
// Spec: spec/gpu/tu/ad_tu_addr.md.  Model: tumodel.quad_addr.
// Children: ad_tu_desc, 3 x ad_tu_lod (u, v, w), 4 x (ad_tu_lsel, ad_tu_tcrd, ad_tu_layer, ad_tu_foot).
//
// FSM:  IDLE -(tx_valid & !desc_busy)-> LA -> LB -> OUT -(ta_ready)-> LA (next pass) | IDLE
//   LA: all 4 lanes' λ, level, level sizes, texel coordinates, layer and level base (registered)
//   LB: all 4 lanes' footprint, addresses and weights (registered on ta_*), and the next pass
// Passes: (slice, level) = (0,0); (1,0) when a masked lane has fw != 0; (0,1) when one has fl != 0;
//         (1,1) after (0,1) when one has fw != 0 at the second level.
// Mutation: MUT_TU_ADDR_FIRST (ta_ctl[5] never set; formal/ad_tu_addr must fail).
module ad_tu_addr #(                                                                                            // module header: parameters, then ports
    parameter NSLOT = 32                           // descriptor slots (formal: fewer)
) (                                                                                                             // end of parameters; ports follow
    input  wire          clk,                      // gclk
    input  wire          rst_n,                    // synchronous reset, active low
    // STATE broadcast
    input  wire          st_we,                    // one-cycle STATE write
    input  wire [9:0]    st_idx,                   // STATE index
    input  wire [31:0]   st_wdata,                 // STATE value
    output wire          desc_busy,                // ad_tu_desc computes level offsets
    output wire          busy,                     // a quad is inside (not IDLE)
    // requests from the SU
    input  wire          tx_valid,                 // a quad
    output wire          tx_ready,                 // taken (IDLE and the descriptors stable)
    input  wire [7:0]    tx_op,                    // [1:0] op, [3] gather / texsz.d, [5:4] component, [6] query
    input  wire [3:0]    tx_slot,                  // descriptor slot
    input  wire          tx_vs,                    // vertex stage: slots 16-31
    input  wire [3:0]    tx_mask,                  // active lanes
    input  wire [639:0]  tx_coord,                 // 4 lanes x 5 words {u, v, lod, dref, third}, lane 0 low
    input  wire [11:0]   tx_off,                   // texel offsets {dw, dv, du}
    input  wire [15:0]   tx_tag,                   // tag
    input  wire          tx_last,                  // last
    // to ad_tu_cache
    output reg           ta_valid,                 // one pass of a quad
    input  wire          ta_ready,                 // taken
    output reg  [511:0]  ta_addr,                  // 4 lanes x 4 slots x byte address
    output reg  [15:0]   ta_bord,                  // 4 lanes x 4 slots: border texel
    output reg  [127:0]  ta_wts,                   // 4 lanes x {fw, fl, fv, fu}
    output reg  [15:0]   ta_tag,                   // tag
    output reg  [3:0]    ta_mask,                  // lanes
    output reg  [18:0]   ta_ctl,                   // control (spec §3)
    output reg  [127:0]  ta_value,                 // per lane: texsz value or texqlod {λ', level}
    output reg           ta_last                   // last
);
    localparam S_IDLE = 2'd0, S_LA = 2'd1, S_LB = 2'd2, S_OUT = 2'd3;   // states
    reg  [1:0]   st;                               // state
    // ---------------- the quad, latched in IDLE ----------------
    reg  [7:0]   q_op;                             // op
    reg  [4:0]   q_slot;                           // {vs, slot}
    reg  [3:0]   q_mask;                           // lanes
    reg  [639:0] q_c;                              // coordinates
    reg  [11:0]  q_off;                            // offsets
    reg  [15:0]  q_tag;                            // tag
    reg          q_last;                           // last
    reg          p17, p18;                         // this pass: second slice, second level
    reg          q_first;                          // this pass is the quad's first
    reg          any_fl;                           // a masked lane has fl != 0 (from pass (0,0))
    reg          nxt_v;                            // a pass follows the one on ta_*
    reg          nxt17, nxt18;                     // that pass
    // ---------------- descriptor ----------------
    wire [31:0]  d_base, d_size, d_image, d_stride, d_samp, d_lod;   // the quad's slot
    wire [1:0]   d_row;                            // rows (0 for tiled)
    wire [15:0]  rd_level;                         // the 4 lanes' levels (LA)
    wire [127:0] rd_loff, rd_plane;                // their level offsets and planes
    ad_tu_desc #(.NSLOT(NSLOT)) u_desc (.clk(clk), .rst_n(rst_n), .st_we(st_we), .st_idx(st_idx), .st_wdata(st_wdata),  // u_desc ad_tu_desc: NSLOT, st_we, st_idx, st_wdata
                       .busy(desc_busy), .rd_slot(q_slot), .rd_base(d_base), .rd_size(d_size),                  // u_desc (cont.): busy, rd_slot, rd_base, rd_size
                       .rd_image(d_image), .rd_stride(d_stride), .rd_samp(d_samp), .rd_lod(d_lod),              // u_desc (cont.): rd_image, rd_stride, rd_samp, rd_lod
                       .rd_row(d_row), .rd_level(rd_level), .rd_loff(rd_loff), .rd_plane(rd_plane));            // u_desc (cont.): rd_row, rd_level, rd_loff, rd_plane
    // ---------------- quad decode (op and descriptor) ----------------
    wire [1:0]  o       = q_op[1:0];               // 0 texl, 1 texb, 2 texf, 3 texsz
    wire        gather  = (o == 2'd0) && q_op[3];  // texl gather
    wire        query   = q_op[6];                 // texqlod / texsz.l
    wire        qlod    = (o == 2'd1) && query;    // texqlod
    wire        nofetch = (o == 2'd3) || qlod;     // no texel fetch
    wire [15:0] w0      = (d_size[15:0]  == 16'd0) ? 16'd1 : d_size[15:0];    // level 0 width
    wire [15:0] h0      = (d_size[31:16] == 16'd0) ? 16'd1 : d_size[31:16];   // height
    wire [3:0]  lvraw   = d_image[3:0];            // level count as written
    wire [3:0]  levels  = (lvraw == 4'd0) ? 4'd1 : (lvraw > 4'd13) ? 4'd13 : lvraw;   // 1..13
    wire [3:0]  maxl    = levels - 4'd1;           // LEVELS - 1
    wire [1:0]  fmt     = (d_image[7:6] == 2'd0) ? d_image[5:4] : 2'd0;  // 0 RGBA8 1 BGRA8 2 D24 3 D32F; 4-15 as 0
    wire        depth   = fmt[1];                  // a depth format
    wire        tiled   = d_image[8];              // 4 x 4 tiles
    wire [2:0]  vtraw   = d_image[11:9];           // view type
    wire [15:0] count   = (d_image[31:16] == 16'd0) ? 16'd1 : d_image[31:16];  // layers / depth
    wire        unn     = d_samp[16];              // unnormalized coordinates
    wire        is3d    = (vtraw == 3'd2) && !unn; // 3D (unnormalized: read as 2D)
    wire        arr     = (vtraw == 3'd1) && !unn; // 2D array
    wire [1:0]  mu      = (unn && !d_samp[1]) ? 2'd2 : d_samp[1:0];   // unnormalized: repeat/mirror -> edge
    wire [1:0]  mv      = (unn && !d_samp[3]) ? 2'd2 : d_samp[3:2];                                             // likewise v
    wire [1:0]  mw      = d_samp[5:4];                                                                          // address mode w (3D)
    wire        filt    = !depth;                  // filtering allowed (depth formats: nearest, no compare in v1)
    wire        mag_lin = filt & d_samp[6];        // MAG filter linear
    wire        min_lin = filt & d_samp[7];        // MIN filter linear
    wire        miplin  = filt & !gather & !unn & d_samp[8];   // mip linear
    wire [2:0]  bc      = d_samp[15:13];           // VkBorderColor
    wire [1:0]  bclass  = (bc[2:1] == 2'd1) ? 2'd1 : (bc[2:1] == 2'd2) ? 2'd2 : 2'd0;  // 0 transp. black 1 opaque black 2 white
    wire [12:0] sbias   = d_samp[31:19];           // mipLodBias, signed 5.8
    wire [11:0] minlod  = d_lod[11:0];             // minLod
    wire [11:0] maxlod  = 12'd4095 - d_lod[23:12]; // maxLod = 15.996 - field
    // ---------------- texb's quad λq ----------------
    wire [16:0] lu, lvv, lw;                       // per axis
    ad_tu_lod u_lu (.a({q_c[2*160 +: 32], q_c[160 +: 32], q_c[0 +: 32]}), .size(w0), .en(1'b1), .lam(lu));      // u_lu ad_tu_lod: a, size, en, lam
    ad_tu_lod u_lv (.a({q_c[2*160+32 +: 32], q_c[160+32 +: 32], q_c[32 +: 32]}), .size(h0), .en(1'b1), .lam(lvv));  // u_lv ad_tu_lod: a, size, en, lam
    ad_tu_lod u_lw (.a({q_c[2*160+128 +: 32], q_c[160+128 +: 32], q_c[128 +: 32]}), .size(count), .en(is3d), .lam(lw));  // u_lw ad_tu_lod: a, size, en, lam
    wire signed [16:0] luv  = ($signed(lu) > $signed(lvv)) ? $signed(lu) : $signed(lvv);  // max(u, v)
    wire signed [16:0] lmax = ($signed(lw) > luv) ? $signed(lw) : luv;                     // max(., w)
    wire [16:0] lam_q = (o == 2'd1) ? lmax : 17'd0;   // λq (texb only)
    // ---------------- stage A: per lane (combinational from the quad; registered at LA) ----------------
    wire [3:0]   a_lvl  [0:3];                     // level
    wire         a_lin  [0:3];                     // bilinear
    wire [7:0]   a_fl   [0:3];                     // second-level weight
    wire [15:0]  a_lamp [0:3];                     // λ'
    wire [15:0]  a_dq   [0:3];                     // texqlod level
    wire [15:0]  a_wl   [0:3], a_hl [0:3], a_dl [0:3];   // level sizes
    wire [30:0]  a_cu   [0:3], a_cv [0:3], a_cw [0:3];   // texel coordinates
    wire [31:0]  a_base [0:3];                     // level base
    wire [31:0]  a_val  [0:3];                     // ta_value word
    genvar g;                                                                                                   // generate loop index
    generate for (g = 0; g < 4; g = g + 1) begin : g_a                                                          // one copy per index
        wire [31:0] cw0 = q_c[160*g +: 32];        // u / x / texsz level
        wire [31:0] cw1 = q_c[160*g + 32 +: 32];   // v / y
        wire [31:0] cw2 = q_c[160*g + 64 +: 32];   // lod / bias / texf level
        wire [31:0] cw4 = q_c[160*g + 128 +: 32];  // layer / w / z
        wire        lin_raw;                       // lsel's linear (before the no-fetch mask)
        ad_tu_lsel u_ls (.op(o), .qlod(qlod), .unn(unn), .gather(gather), .filt(filt), .miplin(miplin),         // u_ls ad_tu_lsel: op, qlod, unn, gather, filt, miplin
                         .mag_lin(mag_lin), .min_lin(min_lin), .pas1(p18), .cw0(cw0), .cw2(cw2),                // u_ls (cont.): mag_lin, min_lin, pas1, cw0, cw2
                         .lam_q(lam_q), .sbias(sbias), .minlod(minlod), .maxlod(maxlod), .maxl(maxl),           // u_ls (cont.): lam_q, sbias, minlod, maxlod, maxl
                         .lvl(a_lvl[g]), .lin(lin_raw), .fl(a_fl[g]), .lamp(a_lamp[g]), .dq(a_dq[g]));          // u_ls (cont.): lvl, lin, fl, lamp, dq
        assign a_lin[g] = lin_raw && !nofetch;     // queries fetch nothing
        wire [15:0] ws = w0 >> a_lvl[g];           // the level's sizes: max(1, size >> level)
        wire [15:0] hs = h0 >> a_lvl[g];                                                                        // h >> level
        wire [15:0] ds = count >> a_lvl[g];                                                                     // depth >> level
        assign a_wl[g] = (ws == 16'd0) ? 16'd1 : ws;                                                            // w_l = max(1, w >> level)
        assign a_hl[g] = (hs == 16'd0) ? 16'd1 : hs;                                                            // h_l = max(1, h >> level)
        assign a_dl[g] = !is3d ? 16'd1 : (ds == 16'd0) ? 16'd1 : ds;   // slices (3D only)
        ad_tu_tcrd u_tc (.cw0(cw0), .cw1(cw1), .cw4(cw4), .mu(mu), .mv(mv), .mw(mw), .wl(a_wl[g]),              // u_tc ad_tu_tcrd: cw0, cw1, cw4, mu, mv, mw, wl
                         .hl(a_hl[g]), .dl(a_dl[g]), .is3d(is3d), .unn(unn),                                    // u_tc (cont.): hl, dl, is3d, unn
                         .cu(a_cu[g]), .cv(a_cv[g]), .cw(a_cw[g]));                                             // u_tc (cont.): cu, cv, cw
        wire [15:0] lyr;                           // the array layer of a sampling op
        ad_tu_layer u_ly (.f(cw4), .cnt(count), .l(lyr));                                                       // u_ly ad_tu_layer: f, cnt, l
        wire [15:0] lyf;                           // texf's layer: the integer clamped
        ad_tu_iclamp u_lf (.v({cw4[31], cw4}), .n(count), .c(lyf));                                             // u_lf ad_tu_iclamp: v, n, c
        wire [15:0] ly = !arr ? 16'd0 : (o == 2'd2) ? lyf : lyr;      // 0 unless a 2D array
        assign rd_level[4*g +: 4] = a_lvl[g];      // read the level's offset and plane
        assign a_base[g] = d_base + {16'b0, ly} * d_stride + rd_loff[32*g +: 32];   // level base
        assign a_val[g] = (o == 2'd3) ? (query ? {28'b0, levels}                     // texsz.l: levels
                                       : q_op[3] ? (arr ? {16'b0, count} : {16'b0, a_dl[g]})   // texsz.d
                                       : {a_hl[g], a_wl[g]})                        // texsz: {h, w}
                        : qlod ? {a_lamp[g], a_dq[g]}                               // texqlod
                        : 32'd0;                                                                                // other ops: 0
    end endgenerate                                                                                             // end of the per-lane copies
    // ---------------- registers between LA and LB ----------------
    reg         b_lin [0:3];                       // bilinear
    reg  [7:0]  b_fl  [0:3];                       // second-level weight
    reg  [15:0] b_wl [0:3], b_hl [0:3], b_dl [0:3];   // level sizes
    reg  [30:0] b_cu [0:3], b_cv [0:3], b_cw [0:3];   // texel coordinates
    reg  [31:0] b_base [0:3], b_plane [0:3];       // level base and plane
    reg  [31:0] b_val [0:3];                       // ta_value word
    // ---------------- stage B: per lane footprint ----------------
    wire [127:0] f_addr [0:3];                     // the lane's slots
    wire [3:0]   f_bord [0:3];                     // border bits
    wire [15:0]  f_fuv  [0:3];                     // {fv, fu}
    wire [7:0]   f_fw   [0:3];                     // slice weight
    generate for (g = 0; g < 4; g = g + 1) begin : g_b                                                          // one copy per index
        ad_tu_foot u_ft (.op(o), .gather(gather), .is3d(is3d), .tiled(tiled), .lin(b_lin[g]), .ra(d_row),       // u_ft ad_tu_foot: op, gather, is3d, tiled, lin, ra
                         .p0(p17), .mu(mu), .mv(mv), .mw(mw), .off(q_off),                                      // u_ft (cont.): p0, mu, mv, mw, off
                         .x(q_c[160*g +: 32]), .y(q_c[160*g + 32 +: 32]), .z(q_c[160*g + 128 +: 32]),           // u_ft (cont.): x, y, z
                         .cu(b_cu[g]), .cv(b_cv[g]), .cw(b_cw[g]), .wl(b_wl[g]), .hl(b_hl[g]), .dl(b_dl[g]),    // u_ft (cont.): cu, cv, cw, wl, hl, dl
                         .lbase(b_base[g]), .plane(b_plane[g]),                                                 // u_ft (cont.): lbase, plane
                         .addr(f_addr[g]), .bord(f_bord[g]), .fuv(f_fuv[g]), .fw(f_fw[g]));                     // u_ft (cont.): addr, bord, fuv, fw
    end endgenerate                                                                                             // end of the per-lane copies
    // quad-level results of stage A and B
    wire        la_anyfl = !nofetch &&                 // queries take one pass
                          ((q_mask[0] && a_fl[0] != 8'd0) || (q_mask[1] && a_fl[1] != 8'd0) ||                  // a masked lane with a second-level weight
                           (q_mask[2] && a_fl[2] != 8'd0) || (q_mask[3] && a_fl[3] != 8'd0));                   // (lanes 2, 3)
    wire        lb_anyfw = !nofetch &&                                                                          // a masked lane needs the second slice
                          ((q_mask[0] && f_fw[0] != 8'd0) || (q_mask[1] && f_fw[1] != 8'd0) ||                  // (lanes 0, 1)
                           (q_mask[2] && f_fw[2] != 8'd0) || (q_mask[3] && f_fw[3] != 8'd0));                   // (lanes 2, 3)
    wire        lb_bil   = (q_mask[0] & b_lin[0]) | (q_mask[1] & b_lin[1]) |                                    // a masked lane is bilinear:
                           (q_mask[2] & b_lin[2]) | (q_mask[3] & b_lin[3]);  // the cache fetches slots 1-3
    // the next pass after this one (spec §4 "Passes")
    reg         n_v, n17, n18;                                                                                  // the pass after this one: exists, slice bit, level bit
    always @(*) begin                                                                                           // combinational block
        n_v = 1'b0; n17 = 1'b0; n18 = 1'b0;                                                                     // default: no further pass
        case ({p17, p18})                                                                                       // by ({p17, p18}
            2'b00: if (lb_anyfw) begin n_v = 1'b1; n17 = 1'b1; end        // the second slice
                   else if (any_fl) begin n_v = 1'b1; n18 = 1'b1; end      // the second level
            2'b10: if (any_fl) begin n_v = 1'b1; n18 = 1'b1; end          // after the second slice
            2'b01: if (lb_anyfw) begin n_v = 1'b1; n17 = 1'b1; n18 = 1'b1; end   // both
            default: ;                                                     // (1,1): the last
        endcase
    end
    assign tx_ready = (st == S_IDLE) && !desc_busy;   // a quad waits while the offsets are computed
    assign busy     = (st != S_IDLE);                                                                           // a quad is inside
    integer l;                                     // lane loop index                                           // loop index
    always @(posedge clk) begin                                                                                 // registers: updated at the rising edge
        if (!rst_n) begin                                                                                       // synchronous reset
            st       <= S_IDLE;                                                                                 // reset: idle
            ta_valid <= 1'b0;                                                                                   // taken
            p17 <= 1'b0; p18 <= 1'b0; q_first <= 1'b1; any_fl <= 1'b0;                                          // pass state cleared
            nxt_v <= 1'b0; nxt17 <= 1'b0; nxt18 <= 1'b0;                                                        // no next pass
            q_op <= 8'd0; q_slot <= 5'd0; q_mask <= 4'd0;                                                       // a defined quad for the descriptor read port
        end else begin                                                                                          // normal operation
            case (st)                                                                                           // by (st
                S_IDLE: if (tx_valid && tx_ready) begin       // take a quad
                    q_op <= tx_op; q_slot <= {tx_vs, tx_slot}; q_mask <= tx_mask; q_c <= tx_coord;              // latch the quad
                    q_off <= tx_off; q_tag <= tx_tag; q_last <= tx_last;                                        // latch the quad (cont.)
                    p17 <= 1'b0; p18 <= 1'b0; q_first <= 1'b1;   // pass (0,0)
                    st <= S_LA;                                                                                 // compute stage A
                end
                S_LA: begin                                    // register stage A
                    for (l = 0; l < 4; l = l + 1) begin                                                         // for each element
                        b_lin[l] <= a_lin[l]; b_fl[l] <= a_fl[l];                                               // filter mode and level weight
                        b_wl[l] <= a_wl[l]; b_hl[l] <= a_hl[l]; b_dl[l] <= a_dl[l];                             // level sizes
                        b_cu[l] <= a_cu[l]; b_cv[l] <= a_cv[l]; b_cw[l] <= a_cw[l];                             // texel coordinates
                        b_base[l] <= a_base[l]; b_plane[l] <= rd_plane[32*l +: 32]; b_val[l] <= a_val[l];       // level base, plane, result value
                    end
                    if (!p17 && !p18) any_fl <= la_anyfl;    // the quad's second-level need, from pass (0,0)
                    st <= S_LB;                                                                                 // compute stage B
                end
                S_LB: begin                                    // register the pass on ta_*
                    for (l = 0; l < 4; l = l + 1) begin                                                         // for each element
                        ta_addr[128*l +: 128] <= nofetch ? 128'd0 : f_addr[l];                                  // the lane's slot addresses (0 for queries)
                        ta_bord[4*l +: 4]     <= nofetch ? 4'd0 : f_bord[l];                                    // border bits
                        ta_wts[32*l +: 32]    <= nofetch ? 32'd0 : {f_fw[l], b_fl[l], f_fuv[l]};                // {fw, fl, fv, fu}
                        ta_value[32*l +: 32]  <= b_val[l];                                                      // texsz / texqlod value
                    end
                    ta_ctl <= {p18, p17, qlod, q_op[5:4], gather, 4'd0, depth, bclass,                          // control, bits 18 down to 6 (spec §3)
`ifdef MUT_TU_ADDR_FIRST                                                                                        // mutation build only (see the header)
                               1'b0,                      // mutation: every pass marked first
`else
                               !q_first,                  // not the first pass
`endif
                               n_v, (o == 2'd2), nofetch, fmt[0], lb_bil};                                      // bits 4 down to 0
                    ta_tag <= q_tag; ta_mask <= q_mask; ta_last <= q_last;                                      // the quad's tag, mask, last
                    nxt_v <= n_v; nxt17 <= n17; nxt18 <= n18;                                                   // remember the next pass
                    ta_valid <= 1'b1;                                                                           // offer the pass
                    st <= S_OUT;                                                                                // wait for ta_ready
                end
                S_OUT: if (ta_ready) begin                     // the pass is taken
                    ta_valid <= 1'b0;                                                                           // taken
                    if (nxt_v) begin                           // the next pass of the quad
                        p17 <= nxt17; p18 <= nxt18; q_first <= 1'b0;                                            // the next pass's slice and level bits
                        st <= S_LA;                                                                             // compute stage A
                    end else
                        st <= S_IDLE;                                                                           // the quad is done
                end
            endcase
        end
    end
endmodule
