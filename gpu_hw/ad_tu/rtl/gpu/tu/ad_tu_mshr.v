// ad_tu_mshr -- miss status holding registers of the texture cache: the lines being fetched (combinational
// lookups, registered state).  Spec: spec/gpu/tu/ad_tu_mshr.md.
// Children: rec_arbiter (lowest free entry), ad_popcount (active count).
//   check  : is a line in flight (an entry refilling this cycle does not count: the cache takes its data
//            from the response bus directly)
//   alloc  : a new miss takes the lowest free entry (an entry refilling this cycle is free); a line already in
//            flight merges (alloc_merged, no new entry; alloc_ready even when full).  While the request waits
//            (alloc_wait) its entry is reserved, so alloc_idx (the AMB tag) holds until the request is taken
//   refill : the response of entry refill_idx frees it; ready_* report its line, error and whether an
//            invalidate happened while it was in flight (stale: the cache must not install it)
// Mutation: MUT_MSHR_NOMERGE allocates a second entry for a line in flight (formal/ad_tu_mshr fails).
module ad_tu_mshr #(                                                                                            // module header: parameters, then ports
    parameter N  = 4,                              // entries
    parameter LW = 27,                             // line address width (ADDR_W - LINE_SHIFT)
    parameter IW = (N > 1) ? $clog2(N) : 1         // entry index width
) (                                                                                                             // end of parameters; ports follow
    input  wire          clk,                      // gclk
    input  wire          rst_n,                    // synchronous reset, active low
    input  wire          inv,                      // invalidate: the entries in flight become stale
    // query
    input  wire [LW-1:0] check_line,               // line to look up
    output wire          check_hit,                // in flight
    output wire [IW-1:0] check_idx,                // its entry
    // allocation
    input  wire          alloc_valid,              // a miss to record (the request is issued this cycle)
    input  wire [LW-1:0] alloc_line,               // its line
    output wire          alloc_ready,              // can be taken (a free entry, or merged)
    output wire [IW-1:0] alloc_idx,                // the entry taken or merged into
    output wire          alloc_merged,             // the line was already in flight
    input  wire          alloc_wait,               // the request is offered but not taken: keep its entry
    // refill (the memory response)
    input  wire          refill_valid,             // a response
    input  wire [IW-1:0] refill_idx,               // its entry (the response tag)
    input  wire          refill_error,             // bus or aperture error
    output wire          ready_valid,              // = refill_valid (an entry completes)
    output wire [LW-1:0] ready_line,               // the entry's line
    output wire [IW-1:0] ready_idx,                // the entry
    output wire          ready_error,              // the error flag
    output wire          ready_stale,              // invalidated while in flight
    // status
    output wire [N-1:0]  active,                   // the entries in flight
    output wire [IW:0]   active_count,             // how many
    output wire          empty,                    // none
    output wire          full                      // all
);
    reg  [LW-1:0] line_q [0:N-1];                  // each entry's line
    reg  [N-1:0]  act;                             // in flight
    reg  [N-1:0]  stale;                           // invalidated while in flight
    wire [N-1:0]  rf_oh = refill_valid ? ({{(N-1){1'b0}}, 1'b1} << refill_idx) : {N{1'b0}};  // refilling entry
    wire [N-1:0]  live  = act & ~rf_oh;            // in flight after this cycle's refill
    // ---- CAM match of the lookup and of the allocation ----
    wire [N-1:0]  chk_m, alc_m;                    // matches
    genvar g;                                                                                                   // generate loop index
    generate for (g = 0; g < N; g = g + 1) begin : g_m                                                          // one copy per index
        assign chk_m[g] = live[g] && (line_q[g] == check_line);                                                 // entry g holds the looked-up line
        assign alc_m[g] = live[g] && (line_q[g] == alloc_line);                                                 // entry g holds the allocated line
    end endgenerate                                                                                             // end of the CAM
    wire [N-1:0]  chk_oh_unused, alc_oh_unused;    // one-hot forms (not needed)
    wire          alc_hit;                         // the allocated line is in flight
    wire [IW-1:0] alc_midx;                        // its entry
    rec_arbiter #(.N(N)) u_chk (.req(chk_m), .grant_onehot(chk_oh_unused), .grant_index(check_idx), .grant_valid(check_hit));  // u_chk rec_arbiter: N, req, grant_onehot, grant_index, grant_valid
    rec_arbiter #(.N(N)) u_alm (.req(alc_m), .grant_onehot(alc_oh_unused), .grant_index(alc_midx), .grant_valid(alc_hit));  // u_alm rec_arbiter: N, req, grant_onehot, grant_index, grant_valid
    // ---- the lowest free entry ----
    wire [N-1:0]  free_oh;                         // one-hot
    wire [IW-1:0] free_idx;                        // index
    wire          free_v;                          // some entry is free
    rec_arbiter #(.N(N)) u_free (.req(~live), .grant_onehot(free_oh), .grant_index(free_idx), .grant_valid(free_v));  // u_free rec_arbiter: N, req, grant_onehot, grant_index, grant_valid
`ifdef MUT_MSHR_NOMERGE                                                                                         // mutation build only (see the header)
    assign alloc_merged = 1'b0;                    // mutation: a line in flight gets a second entry
`else
    assign alloc_merged = alc_hit;                 // secondary miss
`endif
    reg           hold_v;                          // an entry is reserved for a waiting request
    reg  [IW-1:0] hold_idx;                        // that entry (free: only an allocation fills an entry)
    wire [IW-1:0] new_idx = hold_v ? hold_idx : free_idx;   // the entry a new line takes
    assign alloc_ready = alloc_merged || hold_v || free_v;  // merged, reserved, or room
    assign alloc_idx   = alloc_merged ? alc_midx : new_idx;                                                    // the entry merged into, or the free one
    wire          take = alloc_valid && alloc_ready && !alloc_merged;   // a new entry this cycle
    wire [N-1:0]  take_oh = take ? ({{(N-1){1'b0}}, 1'b1} << alloc_idx) : {N{1'b0}};   // that entry, one-hot
    // ---- refill report ----
    assign ready_valid = refill_valid;                                                                          // a refill completes
    assign ready_idx   = refill_idx;                                                                            // its entry
    assign ready_line  = line_q[refill_idx];                                                                    // its line
    assign ready_error = refill_error;                                                                          // its error flag
    assign ready_stale = stale[refill_idx];                                                                     // invalidated while in flight
    // ---- state ----
    integer i;                                                                                                  // loop index
    always @(posedge clk) begin                                                                                 // registers: updated at the rising edge
        if (!rst_n) begin                                                                                       // synchronous reset
            act   <= {N{1'b0}};                    // nothing in flight
            stale <= {N{1'b0}};
            hold_v <= 1'b0;                        // nothing reserved                                                                                 // none stale
        end else begin                                                                                          // normal operation
            act   <= live | take_oh;               // refill frees, allocation takes
            stale <= (inv ? live : (stale & live)) // invalidate marks every live entry
                     & ~take_oh;                   // a new entry is not stale
            hold_v <= alloc_wait && !alloc_merged && !take && (hold_v || free_v);   // reserve only a free entry
        end
        hold_idx <= alloc_idx;                     // the entry offered this cycle
        if (take) line_q[alloc_idx] <= alloc_line; // the new entry's line (datapath, not reset)
    end
    assign active = act;                                                                                        // status: entries in flight
    ad_popcount #(.W(N)) u_cnt (.in(act), .count(active_count));                                                // u_cnt ad_popcount: W, in, count
    assign empty = (act == {N{1'b0}});                                                                          // none in flight
    assign full  = (act == {N{1'b1}});                                                                          // all in flight
endmodule
