// ad_tu_cache -- the texture cache: TC_BYTES, 4-way set associative (tree PLRU), read only, lines from the
// AMB port, non-blocking misses through ad_tu_mshr; one pass of a quad (16 slots) at a time.
// Spec: spec/gpu/tu/ad_tu_cache.md.  Model: tumodel.cache_texels.
// Children: ad_tu_mshr, ad_ram_1r1w (the data: one line a word, index {set, way}).
//
// FSM:  IDLE -(ta_valid)-> SCAN (slots 0-15: issue the misses, up to the MSHR entries) -> capture: LOOK
//       (each slot to look up, skipping the others; per slot: hit -> READ the RAM; in flight -> WAIT for its response; else ISSUE then WAIT; a response
//       for the slot's line in that cycle is taken directly) -> OUT -(tc_ready)-> IDLE.
//       No-fetch passes (texsz, texqlod) go IDLE -> OUT.
// Refills install in the background whatever the state: the set's first invalid way, else the PLRU victim;
// errors and stale responses (an invalidate while in flight) are not installed.  A slot evicted between
// SCAN and its capture misses again and is fetched again; a capture from a response always progresses.
// A slot: the word at its address (4-byte texels), a border slot the raw border texel, unused slots 0.
// Mutation: MUT_TC_NOBYPASS (a line arriving while scanned is requested again and held in two ways).
module ad_tu_cache #(                                                                                           // module header: parameters, then ports
    parameter ADDR_W     = 32,                     // GPU address width
    parameter LINE_BYTES = 32,                     // AMB line: 32 or 64 bytes
    parameter LINE_SHIFT = 5,                      // log2(LINE_BYTES)
    parameter TC_BYTES   = 8192,                   // capacity
    parameter NMSHR      = 4                       // lines in flight
) (                                                                                                             // end of parameters; ports follow
    input  wire                       clk,         // gclk
    input  wire                       rst_n,       // synchronous reset, active low
    input  wire                       inv,         // INVALIDATE[1] / DRAW: every line invalid
    output wire                       busy,        // a pass inside or a line in flight
    // from ad_tu_addr
    input  wire                       ta_valid,    // a pass
    output wire                       ta_ready,    // taken (IDLE)
    input  wire [511:0]               ta_addr,     // 16 slots x byte address
    input  wire [127:0]               ta_wts,      // weights (passed through)
    input  wire [15:0]                ta_tag,      // tag
    input  wire [3:0]                 ta_mask,     // lanes
    input  wire [15:0]                ta_bord,     // border slots
    input  wire [18:0]                ta_ctl,      // control (used: [0] bilinear, [1] format bit, [2] no fetch,
                                                   //   [7:6] border class, [8] depth format)
    input  wire [127:0]               ta_value,    // per-lane value (passed through)
    input  wire                       ta_last,     // last
    // to ad_tu_filter
    output reg                        tc_valid,    // the texels of a pass
    input  wire                       tc_ready,    // taken
    output reg  [511:0]               tc_texels,   // 16 slots x 32 bits
    output reg  [127:0]               tc_wts,                                                                   // weights, as ta_wts
    output reg  [15:0]                tc_tag,                                                                   // tag, as ta_tag
    output reg  [3:0]                 tc_mask,                                                                  // lanes, as ta_mask
    output reg  [15:0]                tc_bord,                                                                  // border slots, as ta_bord
    output reg  [18:0]                tc_ctl,                                                                   // control, as ta_ctl
    output reg  [127:0]               tc_value,                                                                 // per-lane value, as ta_value
    output reg                        tc_last,                                                                  // last, as ta_last
    // AMB client port (read only)
    output wire                       req_valid,   // request
    input  wire                       req_ready,   // taken
    output wire                       req_write,   // 0: reads only
    output wire [ADDR_W-LINE_SHIFT-1:0] req_line,  // line address
    output wire [LINE_BYTES-1:0]      req_be,      // 0 (no writes)
    output wire [LINE_BYTES*8-1:0]    req_wdata,   // 0
    output wire [7:0]                 req_tag,     // the MSHR entry
    input  wire                       rsp_valid,   // response (one cycle, no back-pressure)
    input  wire                       rsp_write,   // a write's response (never here)
    input  wire [7:0]                 rsp_tag,     // the entry answered
    input  wire [LINE_BYTES*8-1:0]    rsp_rdata,   // the line
    input  wire                       rsp_error    // error: the line was not read
);
    localparam LW     = ADDR_W - LINE_SHIFT;       // line address width
    localparam NLINES = TC_BYTES / LINE_BYTES;     // lines
    localparam NSETS  = NLINES / 4;                // sets of 4 ways
    localparam SW     = (NSETS > 1) ? $clog2(NSETS) : 1;   // set index width
    localparam TW     = LW - SW;                   // tag width
    localparam IW     = (NMSHR > 1) ? $clog2(NMSHR) : 1;   // MSHR index width
    localparam WW     = LINE_SHIFT - 2;            // word-in-line index width
    localparam DW     = LINE_BYTES * 8;            // line width in bits
    localparam S_IDLE = 3'd0, S_SCAN = 3'd1, S_LOOK = 3'd2, S_READ = 3'd3, S_WAIT = 3'd4,                       // FSM state encodings (continued on the next line)
               S_ISSUE = 3'd5, S_OUT = 3'd6;       // states
    // ---------------- tags, valid bits, PLRU ----------------
    reg  [TW-1:0] tagm [0:NLINES-1];               // tag of {set, way}
    reg  [NLINES-1:0] vld;                         // line valid
    reg  [2:0]    plru [0:NSETS-1];                // tree PLRU: [0] root (0: victim in ways 0-1), [1] ways 0/1, [2] ways 2/3
    // ---------------- the pass ----------------
    reg  [2:0]   st;                               // state
    reg  [511:0] q_addr;                           // slot addresses
    reg  [15:0]  q_need;                           // slots to look up
    reg  [3:0]   sidx;                             // the slot scanned / captured
    reg  [IW-1:0] widx;                            // the entry waited for
    // ---------------- the slot under consideration ----------------
    wire [31:0]   s_addr = q_addr[32*sidx +: 32];  // its byte address
    wire [LW-1:0] s_line = s_addr[ADDR_W-1:LINE_SHIFT];   // its line
    wire [SW-1:0] s_set  = s_line[SW-1:0];         // its set
    wire [TW-1:0] s_tag  = s_line[LW-1:SW];        // its tag
    wire [WW-1:0] s_word = s_addr[LINE_SHIFT-1:2]; // the word in the line
    wire [3:0]    s_hitv;                          // way hits
    genvar g;                                                                                                   // generate loop index
    generate for (g = 0; g < 4; g = g + 1) begin : g_hit                                                        // one copy per index
        localparam [1:0] GW = g;                   // the way as a 2-bit constant
        assign s_hitv[g] = vld[{s_set, GW}] && (tagm[{s_set, GW}] == s_tag);                                    // way g holds the slot's line
    end endgenerate                                                                                             // end of the per-index copies
    wire          s_hit  = |s_hitv;                // present
    wire [1:0]    s_way  = s_hitv[0] ? 2'd0 : s_hitv[1] ? 2'd1 : s_hitv[2] ? 2'd2 : 2'd3;   // the hit way
    // ---------------- MSHR ----------------
    wire          m_chk_hit, m_alloc_ready, m_merged, m_rdy_v, m_rdy_err, m_rdy_stale, m_empty, m_full;         // MSHR outputs: lookup hit, alloc ready, merged, refill valid/error/stale, empty, full
    wire [IW-1:0] m_chk_idx, m_alloc_idx, m_rdy_idx;                                                            // MSHR entry indexes: lookup, allocation, refill
    wire [LW-1:0] m_rdy_line;                                                                                   // the refilled entry's line
    wire [NMSHR-1:0] m_active;                                                                                  // entries in flight (status)
    wire          rsp_line_now;                    // a response for the slot's line this cycle (below)
    wire [IW:0]   m_count;                                                                                      // number in flight (status)
`ifdef MUT_TC_NOBYPASS                                                                                          // mutation build only (see the header)
    wire          issue_st = (st == S_SCAN && q_need[sidx] && !s_hit && !m_chk_hit) ||   // mutation
`else
    wire          issue_st = (st == S_SCAN && q_need[sidx] && !s_hit && !m_chk_hit && !rsp_line_now) ||         // request the slot's line: SCAN on a true miss,
`endif
                             (st == S_ISSUE);      // the states that request the slot's line
    assign req_valid = issue_st && !m_full;        // a free entry is needed
    wire          fire = req_valid && req_ready;   // the request is taken: record it
    ad_tu_mshr #(.N(NMSHR), .LW(LW)) u_mshr (                                                                   // u_mshr ad_tu_mshr: N, LW
        .clk(clk), .rst_n(rst_n), .inv(inv),                                                                    // u_mshr (cont.): inv
        .check_line(s_line), .check_hit(m_chk_hit), .check_idx(m_chk_idx),                                      // u_mshr (cont.): check_line, check_hit, check_idx
        .alloc_valid(fire), .alloc_line(s_line), .alloc_ready(m_alloc_ready), .alloc_idx(m_alloc_idx),          // u_mshr (cont.): alloc_valid, alloc_line, alloc_ready, alloc_idx
        .alloc_merged(m_merged), .alloc_wait(req_valid && !req_ready),                                                                                // u_mshr (cont.): alloc_merged
        .refill_valid(rsp_valid && !rsp_write), .refill_idx(rsp_tag[IW-1:0]), .refill_error(rsp_error),         // u_mshr (cont.): refill_valid, refill_idx, refill_error
        .ready_valid(m_rdy_v), .ready_line(m_rdy_line), .ready_idx(m_rdy_idx), .ready_error(m_rdy_err),         // u_mshr (cont.): ready_valid, ready_line, ready_idx, ready_error
        .ready_stale(m_rdy_stale), .active(m_active), .active_count(m_count), .empty(m_empty), .full(m_full));  // u_mshr (cont.): ready_stale, active, active_count, empty, full
    assign req_write = 1'b0;                       // the texture cache never writes
    assign req_line  = s_line;                     // the slot's line
    assign req_be    = {LINE_BYTES{1'b0}};                                                                      // no byte enables (no writes)
    assign req_wdata = {DW{1'b0}};                                                                              // no write data
    assign req_tag   = {{(8-IW){1'b0}}, m_alloc_idx};   // the entry the response returns to
    // a response for the slot's line in this cycle (taken directly, before the tags see it)
    assign        rsp_line_now = m_rdy_v && (m_rdy_line == s_line);                                             // a response for this slot's line arrives this cycle
    wire [DW-1:0] rsp_word_sh  = rsp_rdata >> {s_word, 5'b0};      // the slot's word of the response
    wire [31:0]   rsp_word     = rsp_error ? 32'd0 : rsp_word_sh[31:0];   // error: 0
    // ---------------- data RAM ----------------
    wire          ram_we;                          // install a refill
    wire [SW+1:0] ram_wa;                          // where
    wire          ram_re = (st == S_LOOK) && q_need[sidx] && !rsp_line_now && s_hit;   // read a hit
    wire [DW-1:0] ram_rq;                          // the line read (cycle after ram_re)
    ad_ram_1r1w #(.DW(DW), .AW(SW + 2)) u_ram (.clk(clk), .we(ram_we), .wa(ram_wa), .wd(rsp_rdata),             // u_ram ad_ram_1r1w: DW, AW, we, wa, wd
                                               .re(ram_re), .ra({s_set, s_way}), .rq(ram_rq));                  // u_ram (cont.): re, ra, rq
    wire [DW-1:0] ram_sh   = ram_rq >> {s_word, 5'b0};             // the slot's word of the line read
    // ---------------- refill install ----------------
    wire [SW-1:0] i_set  = m_rdy_line[SW-1:0];     // the refilled line's set
    wire [3:0]    i_inv;                           // its invalid ways
    generate for (g = 0; g < 4; g = g + 1) begin : g_inv                                                        // one copy per index
        localparam [1:0] GV = g;                   // the way as a 2-bit constant
        assign i_inv[g] = !vld[{i_set, GV}];                                                                    // way g of the refill's set is empty
    end endgenerate                                                                                             // end of the per-index copies
    wire [2:0]    i_pl   = plru[i_set];            // its PLRU bits
    wire [1:0]    i_vict = i_pl[0] ? {1'b1, i_pl[2]} : {1'b0, i_pl[1]};   // the PLRU victim
    wire [1:0]    i_way  = i_inv[0] ? 2'd0 : i_inv[1] ? 2'd1 : i_inv[2] ? 2'd2 : i_inv[3] ? 2'd3 : i_vict;      // the way to fill: an empty one first, else the PLRU victim
    assign ram_we = m_rdy_v && !m_rdy_err && !m_rdy_stale;   // a good, current refill
    assign ram_wa = {i_set, i_way};                                                                             // RAM index {set, way} of the fill
    // PLRU after touching way w: point away from it
    function [2:0] plru_touch(input [2:0] p, input [1:0] w);                                                    // the PLRU bits after using way w
        plru_touch = w[1] ? {!w[0], p[1], 1'b0}    // ways 2/3 used: root points to 0-1, leaf to the other
                          : {p[2], !w[0], 1'b1};   // ways 0/1 used: root points to 2-3
    endfunction                                                                                                 // end of plru_touch
    // ---------------- border texel ----------------
    wire [1:0]  bcl = ta_ctl[7:6];                 // class
    wire [31:0] btx = !ta_ctl[8] ? ((bcl == 2'd2) ? 32'hFFFF_FFFF : (bcl == 2'd1) ? 32'hFF00_0000 : 32'd0)      // the raw border texel: colour formats by class,
                    : ta_ctl[1]  ? ((bcl == 2'd2) ? 32'h3F80_0000 : 32'd0)      // D32F: 1.0 or 0.0
                    :              ((bcl == 2'd2) ? 32'h00FF_FFFF : 32'd0);     // D24: all ones or 0
    // ---------------- the slots a pass looks up ----------------
    wire [15:0] use_s;                             // slots that carry a texel (fetched or border)
    generate for (g = 0; g < 16; g = g + 1) begin : g_need                                                      // one copy per index
        assign use_s[g] = !ta_ctl[2] && ta_mask[g / 4] && (ta_ctl[0] || (g % 4) == 0);                          // slot g carries a texel: fetching, its lane masked in, slot 0 or bilinear
    end endgenerate                                                                                             // end of the per-index copies
    assign ta_ready = (st == S_IDLE) && !tc_valid; // one pass at a time
    wire [15:0] after   = q_need & ~((16'd2 << sidx) - 16'd1);                                                  // the slots to look up above sidx
    wire [15:0] nx_oh_unused;                                                                                   // one-hot form (not needed)
    wire [3:0]  nx_idx;                                                                                         // the next slot to look up
    wire        nx_v;                                                                                           // there is one
    rec_arbiter #(.N(16)) u_next (.req(after), .grant_onehot(nx_oh_unused), .grant_index(nx_idx), .grant_valid(nx_v)); // lowest such slot (ad_common)
    wire        last_slot = !nx_v;                                                                              // the scan / capture ends after this slot
    wire [15:0] need_in = use_s & ~ta_bord;                                                                     // the slots a new pass looks up
    wire [15:0] f_oh_unused;                                                                                    // one-hot form (not needed)
    wire [3:0]  f_idx;                                                                                          // the first of them
    wire        f_v;                                                                                            // there is one
    rec_arbiter #(.N(16)) u_first (.req(need_in), .grant_onehot(f_oh_unused), .grant_index(f_idx), .grant_valid(f_v)); // lowest such slot (ad_common)
    reg  [3:0]  first;                                                                                          // the pass's first slot to look up (the capture restarts there)
    // ---------------- FSM ----------------
    integer k;                                                                                                  // loop index
    always @(posedge clk) begin                                                                                 // registers: updated at the rising edge
        if (!rst_n) begin                                                                                       // synchronous reset
            st       <= S_IDLE;                                                                                 // reset: no pass
            tc_valid <= 1'b0;                                                                                   // handed over
            sidx     <= 4'd0;                                                                                   // slot pointer at 0
            vld      <= {NLINES{1'b0}};                                                                         // every line invalid
            for (k = 0; k < NSETS; k = k + 1) plru[k] <= 3'd0;                                                  // PLRU bits cleared
        end else begin                                                                                          // normal operation
            case (st)                                                                                           // by (st
                S_IDLE: if (ta_valid && ta_ready) begin    // take a pass
                    q_addr <= ta_addr;                                                                          // keep the slot addresses
                    q_need <= use_s & ~ta_bord;            // border slots are not looked up
                    for (k = 0; k < 16; k = k + 1)         // border texels now, the rest 0 until captured
                        tc_texels[32*k +: 32] <= (use_s[k] && ta_bord[k]) ? btx : 32'd0;                        // border texel or 0 for now
                    tc_wts <= ta_wts; tc_tag <= ta_tag; tc_mask <= ta_mask; tc_bord <= ta_bord;                 // pass-through fields
                    tc_ctl <= ta_ctl; tc_value <= ta_value; tc_last <= ta_last;                                 // pass-through fields
                    sidx <= f_idx; first <= f_idx;                                                              // start at the first slot to look up
                    st <= !f_v ? S_OUT : S_SCAN;           // nothing to fetch: out
                    tc_valid <= !f_v;                                                  // offered at once when nothing is to be fetched
                end
                S_SCAN: begin                              // issue the misses ahead of the capture
`ifdef MUT_TC_NOBYPASS                                                                                          // mutation build only (see the header)
                    if (!q_need[sidx] || s_hit || m_chk_hit || fire) begin                                      // mutation variant of the next condition
`else
                    if (!q_need[sidx] || s_hit || m_chk_hit || rsp_line_now || fire) begin                      // the slot needs no request now (or its request was taken)
`endif
                        sidx <= nx_idx;                    // this slot is covered: the next one to look up
                        if (last_slot) begin sidx <= first; st <= S_LOOK; end                                   // scan done: capture from the first slot
                    end else if (m_full) begin             // no entry: capture from slot 0 now
                        sidx <= first; st <= S_LOOK;                                                            // MSHR full: stop scanning, capture from the first slot
                    end
                end
                S_LOOK: begin                              // capture slot sidx
                    if (!q_need[sidx] || rsp_line_now) begin   // unused, or its line arrives now
                        if (q_need[sidx]) tc_texels[32*sidx +: 32] <= rsp_word;                                 // taken from the response bus
                        sidx <= nx_idx;                                                                         // next slot to look up
                        if (last_slot) begin st <= S_OUT; tc_valid <= 1'b1; end                                 // every slot captured: offer the pae pass
                    end else if (s_hit) begin              // present: read it
                        plru[s_set] <= plru_touch(plru[s_set], s_way);                                          // the hit way becomes most recent
                        st <= S_READ;                                                                           // the RAM word comes next cycle
                    end else if (m_chk_hit) begin          // in flight: wait for it
                        widx <= m_chk_idx;                                                                      // the entry fetching the line
                        st <= S_WAIT;                                                                           // wait for its response
                    end else
                        st <= S_ISSUE;                     // request it
                end
                S_READ: begin                              // the RAM word
                    tc_texels[32*sidx +: 32] <= ram_sh[31:0];                                                   // the hit word
                    sidx <= nx_idx;                                                                             // next slot to look up
                    if (last_slot) begin st <= S_OUT; tc_valid <= 1'b1; end                                     // every slot captured: offer the pae pass
                    else st <= S_LOOK;                                                                          // next slot
                end
                S_WAIT: if (m_rdy_v && m_rdy_idx == widx) begin   // its response
                    tc_texels[32*sidx +: 32] <= rsp_word;                                                       // the awaited response's word (0 on error)
                    sidx <= nx_idx;                                                                             // next slot to look up
                    if (last_slot) begin st <= S_OUT; tc_valid <= 1'b1; end                                     // every slot captured: offer the pae pass
                    else st <= S_LOOK;                                                                          // next slot
                end
                S_ISSUE: if (fire) begin                   // requested
                    widx <= m_alloc_idx;                                                                        // the entry just allocated
                    st <= S_WAIT;                                                                               // wait for its response
                end
                S_OUT: if (tc_ready) begin                 // the filter takes the pass
                    tc_valid <= 1'b0;                                                                           // handed over
                    st <= S_IDLE;                                                                               // ready for the next pass
                end
                default: st <= S_IDLE;                                                                          // unused encodings recover to IDLE
            endcase
            // ---- background refill install (after the capture's PLRU touch: the fill wins) ----
            if (ram_we) begin                                                                                   // a good, current refill: install it
                tagm[{i_set, i_way}] <= m_rdy_line[LW-1:SW];                                                    // its tag
                vld[{i_set, i_way}]  <= 1'b1;                                                                   // valid
                plru[i_set] <= plru_touch(i_pl, i_way);                                                         // the filled way becomes most recent
            end
            if (inv) vld <= {NLINES{1'b0}};           // invalidate wins
        end
    end
    assign busy = (st != S_IDLE) || tc_valid || !m_empty;                                                       // a pass inside, offered, or a line in flight
`ifdef AD_FV_TC                                                                                                 // formal build only
    // formal-only invariant (formal/ad_tu_cache): a line is never held in two ways of its set (a refill never
    // installs a line already present)
    integer fa, fb;                                // way indices                                               // loop index
    always @(*) if (rst_n)                                                                                      // combinational block
        for (fa = 0; fa < NLINES; fa = fa + 1)                                                                  // every pair of lines
            for (fb = fa + 1; fb < NLINES; fb = fb + 1)                                                         // (each pair once)
                if ((fa / 4) == (fb / 4) && vld[fa] && vld[fb]) assert (tagm[fa] != tagm[fb]);                  // two valid ways of one set never hold the same tag
`endif
endmodule
