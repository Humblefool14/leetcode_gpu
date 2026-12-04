// ad_tu_desc -- the TU's texture descriptors (STATE 0x090-0x18F fragment slots 0-15, 0x200-0x2FF vertex
// slots 16-31; 16 words a slot) and the byte offsets of their mip levels.
// Spec: spec/gpu/tu/ad_tu_desc.md.  Model: tumodel.level_offsets / tumodel.Desc.
// Children: ad_tu_plane (1 for the offset sum + 4 for the read ports), rec_arbiter (lowest marked slot).
//
// Kept per slot: words 0-5 (BASE, SIZE, IMAGE, LAYER_STRIDE, SAMPLER, LOD) and TEX_ROW[1:0] (word 7).
// A write of SIZE, IMAGE or ROW marks the slot; reset marks every slot.  One slot at a time, the lowest
// marked first, levels 1-12 are computed one a cycle:  O_0 = 0, O_{l+1} = O_l + P_l * D_l  (32-bit wrap;
// D_l = max(1, count >> l) for the 3D view type, else 1), kept as bits 31:6 (every P_l is a multiple of 64).
// A write to the slot being computed marks it again.  busy = a slot marked or being computed.
// Mutation: MUT_TU_DESC_NOREMARK (formal/ad_tu_desc must fail).
module ad_tu_desc #(                                                                                            // module header: parameters, then ports
    parameter NSLOT = 32                           // descriptor slots (32: 16 fragment + 16 vertex)
) (                                                                                                             // end of parameters; ports follow
    input  wire          clk,                      // gclk
    input  wire          rst_n,                    // synchronous reset, active low
    input  wire          st_we,                    // one-cycle STATE write
    input  wire [9:0]    st_idx,                   // STATE index
    input  wire [31:0]   st_wdata,                 // STATE value
    output wire          busy,                     // offsets being computed (or pending)
    input  wire [4:0]    rd_slot,                  // read port: the slot (combinational)
    output wire [31:0]   rd_base,                  // TEX_BASE
    output wire [31:0]   rd_size,                  // TEX_SIZE
    output wire [31:0]   rd_image,                 // TEX_IMAGE
    output wire [31:0]   rd_stride,                // TEX_LAYER_STRIDE
    output wire [31:0]   rd_samp,                  // TEX_SAMPLER
    output wire [31:0]   rd_lod,                   // TEX_LOD
    output wire [1:0]    rd_row,                   // TEX_ROW[1:0] as it applies (0 for tiled slots)
    input  wire [15:0]   rd_level,                 // 4 level read ports, 4 bits each (one per lane)
    output wire [127:0]  rd_loff,                  // O_level of each port (32 bits each)
    output wire [127:0]  rd_plane                  // P_level of each port
`ifdef AD_FV_DESC                                                                                               // formal build only
    // formal-only observation ports (formal/ad_tu_desc: which slot is computed, and when it finishes)
    ,output wire         fv_act                    // a slot is being computed
    ,output wire [4:0]   fv_cur                    // that slot
    ,output wire [3:0]   fv_lv                     // the level being added
    ,output wire [31:0]  fv_mark                   // the marked slots
`endif
);
    localparam SW = (NSLOT > 1) ? $clog2(NSLOT) : 1;   // slot index width
    // ---------------- storage ----------------
    reg  [31:0] w_base   [0:NSLOT-1];              // word 0
    reg  [31:0] w_size   [0:NSLOT-1];              // word 1
    reg  [31:0] w_image  [0:NSLOT-1];              // word 2
    reg  [31:0] w_stride [0:NSLOT-1];              // word 3
    reg  [31:0] w_samp   [0:NSLOT-1];              // word 4
    reg  [31:0] w_lod    [0:NSLOT-1];              // word 5
    reg  [1:0]  w_row    [0:NSLOT-1];              // word 7, bits 1:0
    reg  [25:0] offs     [0:NSLOT*12-1];           // O_1..O_12 of each slot, bits 31:6 (slot*12 + l-1)
    reg  [NSLOT-1:0] mark;                         // slots whose offsets must be computed
    // ---------------- STATE decode ----------------
    wire        frag  = (st_idx >= 10'h090) && (st_idx <= 10'h18F);   // fragment slots 0-15
    wire        vert  = (st_idx[9:8] == 2'b10);                        // vertex slots 16-31 (0x200-0x2FF)
    wire [9:0]  frel  = st_idx - 10'h090;                              // offset into the fragment range
    wire [4:0]  wslot = frag ? {1'b0, frel[7:4]} : {1'b1, st_idx[7:4]};   // the slot written
    wire [3:0]  wword = st_idx[3:0];                                   // the word (0x090 is 16-aligned)
    wire        wsel  = st_we && (frag || vert) && ({27'b0, wslot} < NSLOT);  // a write of a kept slot
    wire        wmark = wsel && (wword == 4'd1 || wword == 4'd2 || wword == 4'd7);  // SIZE, IMAGE, ROW
    // ---------------- the offset computation ----------------
    reg         act;                               // a slot is being computed
    reg  [SW-1:0] cur;                             // that slot
    reg  [3:0]  lv;                                // the level whose plane is added this cycle (0..11)
    reg  [31:0] acc;                               // O_lv
    wire [NSLOT-1:0] pick_oh;                      // lowest marked slot, one-hot
    wire [SW-1:0]    pick;                         // its index
    wire             pick_v;                       // some slot is marked
    rec_arbiter #(.N(NSLOT)) u_pick (.req(mark), .grant_onehot(pick_oh), .grant_index(pick), .grant_valid(pick_v));  // u_pick rec_arbiter: N, req, grant_onehot, grant_index, grant_valid
    wire [31:0] c_size  = w_size[cur];             // the computed slot's size
    wire [31:0] c_image = w_image[cur];            // its image word
    wire        c_tiled = c_image[8];              // tiled layout
    wire [1:0]  c_ra    = c_tiled ? 2'd0 : w_row[cur];   // rows apply to linear slots only
    wire [31:0] c_plane;                           // P_lv
    ad_tu_plane u_cpl (.sz(c_size), .tiled(c_tiled), .ra(c_ra), .l(lv), .plane(c_plane));                       // u_cpl ad_tu_plane: sz, tiled, ra, l, plane
    wire [15:0] c_cnt   = (c_image[31:16] == 16'd0) ? 16'd1 : c_image[31:16];   // count, 0 as 1
    wire [15:0] c_dsh   = c_cnt >> lv;             // count >> lv
    wire [15:0] c_d     = (c_image[11:9] != 3'd2) ? 16'd1           // not 3D: one slice
                        : (c_dsh == 16'd0) ? 16'd1 : c_dsh;          // 3D: max(1, count >> lv)
    wire [31:0] c_next  = acc + c_plane * {16'b0, c_d};             // O_{lv+1} (32-bit wrap)
    integer s;                                     // reset loop index                                          // loop index
    always @(posedge clk) begin                                                                                 // registers: updated at the rising edge
        if (!rst_n) begin                                                                                       // synchronous reset
            mark <= {NSLOT{1'b1}};                 // compute every slot's offsets after reset
            act  <= 1'b0;                          // idle
            cur  <= {SW{1'b0}};                                                                                 // no slot
            lv   <= 4'd0;                                                                                       // level 0
            acc  <= 32'd0;                                                                                      // O_0
            for (s = 0; s < NSLOT; s = s + 1) begin   // descriptors read as 0 after reset
                w_base[s] <= 32'd0; w_size[s] <= 32'd0; w_image[s] <= 32'd0;                                    // words cleared
                w_stride[s] <= 32'd0; w_samp[s] <= 32'd0; w_lod[s] <= 32'd0; w_row[s] <= 2'd0;                  // words cleared (cont.)
            end
        end else begin                                                                                          // normal operation
            // ---- start the next marked slot, or advance one level ----
            if (!act && pick_v) begin              // idle with a marked slot
                act  <= 1'b1;                      // start it
                cur  <= pick;                      // the lowest marked
                lv   <= 4'd0;                      // from level 0's plane
                acc  <= 32'd0;                     // O_0 = 0
                mark <= mark & ~pick_oh;           // taken (a write below in this cycle marks it again)
            end else if (act) begin                // computing
                offs[cur * 12 + lv] <= c_next[31:6];   // O_{lv+1}
                acc <= c_next;                     // carried to the next level
                lv  <= lv + 4'd1;                  // next level
                if (lv == 4'd11) act <= 1'b0;      // O_12 written: done
            end
            // ---- STATE writes ----
            if (wsel) begin                                                                                     // a write of a kept slot: store the word
                case (wword)                                                                                    // by (wword
                    4'd0: w_base[wslot[SW-1:0]]   <= st_wdata;   // TEX_BASE
                    4'd1: w_size[wslot[SW-1:0]]   <= st_wdata;   // TEX_SIZE
                    4'd2: w_image[wslot[SW-1:0]]  <= st_wdata;   // TEX_IMAGE
                    4'd3: w_stride[wslot[SW-1:0]] <= st_wdata;   // TEX_LAYER_STRIDE
                    4'd4: w_samp[wslot[SW-1:0]]   <= st_wdata;   // TEX_SAMPLER
                    4'd5: w_lod[wslot[SW-1:0]]    <= st_wdata;   // TEX_LOD
                    4'd7: w_row[wslot[SW-1:0]]    <= st_wdata[1:0];  // TEX_ROW[1:0]
                    default: ;                     // words 6, 8-15: not kept in v1
                endcase
            end
`ifdef MUT_TU_DESC_NOREMARK                                                                                     // mutation build only (see the header)
            if (wmark && !(act && cur == wslot[SW-1:0])) mark[wslot[SW-1:0]] <= 1'b1;   // mutation: lost re-mark
`else
            if (wmark) mark[wslot[SW-1:0]] <= 1'b1;   // the layout changed: compute again (wins over the take)
`endif
        end
    end
    assign busy = act || (|mark);                  // STATUS.TU_BUSY's descriptor part
`ifdef AD_FV_DESC                                                                                               // formal build only
    assign fv_act = act;                           // observation for the formal harness
    assign fv_cur = {{(5-SW){1'b0}}, cur};                                                                      // observation: the slot computed
    assign fv_lv  = lv;                                                                                         // observation: the level
    assign fv_mark = {{(32-NSLOT){1'b0}}, mark};                                                                // observation: the marked slots
`endif
    // ---------------- read port ----------------
    wire [SW-1:0] rs = rd_slot[SW-1:0];            // the slot read
    assign rd_base   = w_base[rs];                                                                              // word 0 of the read slot
    assign rd_size   = w_size[rs];                                                                              // word 1
    assign rd_image  = w_image[rs];                                                                             // word 2
    assign rd_stride = w_stride[rs];                                                                            // word 3
    assign rd_samp   = w_samp[rs];                                                                              // word 4
    assign rd_lod    = w_lod[rs];                                                                               // word 5
    assign rd_row    = w_image[rs][8] ? 2'd0 : w_row[rs];   // tiled slots: rows do not apply
    genvar g;                                                                                                   // generate loop index
    generate for (g = 0; g < 4; g = g + 1) begin : g_lv                                                         // one copy per index
        wire [3:0] l = rd_level[4*g +: 4];         // this port's level
        assign rd_loff[32*g +: 32] = (l == 4'd0 || l > 4'd12) ? 32'd0          // O_0 = 0
                                   : {offs[rs * 12 + l - 1], 6'b0};             // O_l
        ad_tu_plane u_pl (.sz(w_size[rs]), .tiled(w_image[rs][8]), .ra(rd_row), .l(l),                          // u_pl ad_tu_plane: sz, tiled, ra, l
                          .plane(rd_plane[32*g +: 32]));                       // P_l                           // u_pl (cont.): plane
    end endgenerate                                                                                             // end of the read ports
endmodule
