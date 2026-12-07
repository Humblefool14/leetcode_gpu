// ad_tu -- the texture unit (v1): addressing, cache, filter; one AMB client.
// Spec: spec/gpu/tu/ad_tu.md.  Model: tumodel.tu_quad.
// Children: ad_tu_addr (with ad_tu_desc), ad_tu_cache (with ad_tu_mshr), ad_tu_filter.
// Quads leave in request order: each block keeps order (one pass at a time in the address stage and the
// cache, a FIFO in the filter).  Mutation: MUT_TU_BUSY_NOTR (formal/ad_tu must fail).
module ad_tu #(                                                                                                 // module header: parameters, then ports
    parameter ADDR_W     = 32,                     // GPU address width
    parameter LINE_BYTES = 32,                     // AMB line: 32 or 64 bytes
    parameter LINE_SHIFT = 5,                      // log2(LINE_BYTES)
    parameter TC_BYTES   = 8192,                   // texture cache size
    parameter NMSHR      = 4,                      // texture cache lines in flight
    parameter NSLOT      = 32                      // descriptor slots (formal: fewer)
) (                                                                                                             // end of parameters; ports follow
    input  wire                         clk,       // gclk
    input  wire                         rst_n,     // synchronous reset, active low
    // STATE broadcast
    input  wire                         st_we,     // one-cycle STATE write
    input  wire [9:0]                   st_idx,    // STATE index
    input  wire [31:0]                  st_wdata,  // STATE value
    input  wire                         inv,       // INVALIDATE[1] (T$)
    output wire                         busy,      // STATUS.TU_BUSY
    // requests from the SU
    input  wire                         tx_valid,  // a quad
    output wire                         tx_ready,  // taken
    input  wire [7:0]                   tx_op,     // op and modifiers
    input  wire [3:0]                   tx_slot,   // descriptor slot
    input  wire                         tx_vs,     // vertex stage's slots
    input  wire [3:0]                   tx_mask,   // lanes
    input  wire [639:0]                 tx_coord,  // 4 lanes x 5 words
    input  wire [11:0]                  tx_off,    // texel offsets
    input  wire [15:0]                  tx_tag,    // tag
    input  wire                         tx_last,   // last
    // return
    output wire                         tr_valid,  // a quad's result (in request order)
    input  wire                         tr_ready,  // taken
    output wire [15:0]                  tr_tag,    // tag
    output wire [511:0]                 tr_data,   // 4 lanes x RGBA fp32
    output wire                         tr_last,   // last
    // AMB client port
    output wire                         req_valid, // request
    input  wire                         req_ready, // taken
    output wire                         req_write, // 0: reads only
    output wire [ADDR_W-LINE_SHIFT-1:0] req_line,  // line address
    output wire [LINE_BYTES-1:0]        req_be,    // 0
    output wire [LINE_BYTES*8-1:0]      req_wdata, // 0
    output wire [7:0]                   req_tag,   // tag
    input  wire                         rsp_valid, // response
    input  wire                         rsp_write, // a write's response
    input  wire [7:0]                   rsp_tag,   // its tag
    input  wire [LINE_BYTES*8-1:0]      rsp_rdata, // the line
    input  wire                         rsp_error  // error
);
    // ---- address stage -> cache ----
    wire         ta_valid, ta_ready, ta_last;                                                                   // address stage -> cache: handshake and last
    wire [511:0] ta_addr;                                                                                       // 16 slot addresses
    wire [15:0]  ta_bord, ta_tag;                                                                               // border bits, tag
    wire [127:0] ta_wts, ta_value;                                                                              // weights, per-lane value
    wire [3:0]   ta_mask;                                                                                       // lanes
    wire [18:0]  ta_ctl;                                                                                        // control
    wire         desc_busy, a_busy;                                                                             // descriptor offsets computing; a quad in the address stage
    ad_tu_addr #(.NSLOT(NSLOT)) u_addr (.clk(clk), .rst_n(rst_n), .st_we(st_we), .st_idx(st_idx), .st_wdata(st_wdata),  // u_addr ad_tu_addr: NSLOT, st_we, st_idx, st_wdata
                       .desc_busy(desc_busy), .busy(a_busy),                                                    // u_addr (cont.): desc_busy, busy
                       .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_op(tx_op), .tx_slot(tx_slot), .tx_vs(tx_vs),  // u_addr (cont.): tx_valid, tx_ready, tx_op, tx_slot, tx_vs
                       .tx_mask(tx_mask), .tx_coord(tx_coord), .tx_off(tx_off), .tx_tag(tx_tag), .tx_last(tx_last),  // u_addr (cont.): tx_mask, tx_coord, tx_off, tx_tag, tx_last
                       .ta_valid(ta_valid), .ta_ready(ta_ready), .ta_addr(ta_addr), .ta_bord(ta_bord),          // u_addr (cont.): ta_valid, ta_ready, ta_addr, ta_bord
                       .ta_wts(ta_wts), .ta_tag(ta_tag), .ta_mask(ta_mask), .ta_ctl(ta_ctl),                    // u_addr (cont.): ta_wts, ta_tag, ta_mask, ta_ctl
                       .ta_value(ta_value), .ta_last(ta_last));                                                 // u_addr (cont.): ta_value, ta_last
    // ---- cache -> filter ----
    wire         tc_valid, tc_ready, tc_last;                                                                   // cache -> filter: handshake and last
    wire [511:0] tc_texels;                                                                                     // 16 raw texels
    wire [127:0] tc_wts, tc_value;                                                                              // weights, per-lane value
    wire [15:0]  tc_tag, tc_bord;                                                                               // tag, border bits
    wire [3:0]   tc_mask;                                                                                       // lanes
    wire [18:0]  tc_ctl;                                                                                        // control
    wire         c_busy;                                                                                        // the cache holds a pass or a line in flight
    ad_tu_cache #(.ADDR_W(ADDR_W), .LINE_BYTES(LINE_BYTES), .LINE_SHIFT(LINE_SHIFT), .TC_BYTES(TC_BYTES),       // the texture cache: parameters
                  .NMSHR(NMSHR)) u_cache (                                                                      // instance u_cache
        .clk(clk), .rst_n(rst_n), .inv(inv), .busy(c_busy),                                                     // clock, reset, invalidate, busy
        .ta_valid(ta_valid), .ta_ready(ta_ready), .ta_addr(ta_addr), .ta_wts(ta_wts), .ta_tag(ta_tag),          // from the address stage
        .ta_mask(ta_mask), .ta_bord(ta_bord), .ta_ctl(ta_ctl), .ta_value(ta_value), .ta_last(ta_last),          // from the address stage (cont.)
        .tc_valid(tc_valid), .tc_ready(tc_ready), .tc_texels(tc_texels), .tc_wts(tc_wts), .tc_tag(tc_tag),      // to the filter
        .tc_mask(tc_mask), .tc_bord(tc_bord), .tc_ctl(tc_ctl), .tc_value(tc_value), .tc_last(tc_last),          // to the filter (cont.)
        .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write), .req_line(req_line),               // AMB requests
        .req_be(req_be), .req_wdata(req_wdata), .req_tag(req_tag), .rsp_valid(rsp_valid),                       // AMB requests (cont.), responses
        .rsp_write(rsp_write), .rsp_tag(rsp_tag), .rsp_rdata(rsp_rdata), .rsp_error(rsp_error));                // AMB responses (cont.)
    // ---- filter -> return ----
    wire         f_idle;                                                                                        // the filter holds no quad
    ad_tu_filter u_filt (.clk(clk), .rst_n(rst_n), .tc_valid(tc_valid), .tc_ready(tc_ready),                    // u_filt ad_tu_filter: tc_valid, tc_ready
                         .tc_texels(tc_texels), .tc_wts(tc_wts), .tc_tag(tc_tag), .tc_mask(tc_mask),            // u_filt (cont.): tc_texels, tc_wts, tc_tag, tc_mask
                         .tc_ctl(tc_ctl), .tc_value(tc_value), .tc_last(tc_last), .idle(f_idle),                // u_filt (cont.): tc_ctl, tc_value, tc_last, idle
                         .tr_valid(tr_valid), .tr_ready(tr_ready), .tr_tag(tr_tag), .tr_data(tr_data),          // u_filt (cont.): tr_valid, tr_ready, tr_tag, tr_data
                         .tr_last(tr_last));                                                                    // u_filt (cont.): tr_last
    // STATUS.TU_BUSY: a quad anywhere, the descriptors' offsets, a line in flight
`ifdef MUT_TU_BUSY_NOTR                                                                                         // mutation build only (see the header)
    assign busy = tx_valid | a_busy | ta_valid | desc_busy | c_busy | tc_valid;   // mutation: the filter forgotten
`else
    assign busy = tx_valid | a_busy | ta_valid | desc_busy | c_busy | tc_valid | !f_idle | tr_valid;            // any quad, offset computation or line in flight
`endif
endmodule
