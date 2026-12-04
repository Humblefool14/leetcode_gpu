// ============================================================================
// atg_mmu_arb -- round-robin arbiter for L1 miss requests into the shared L2
// ----------------------------------------------------------------------------
// Programmable priority encoder (PPE): a binary winner register sets two
// masks, and two simple priority encoders (SPEs, rec_arbiter below, lowest
// index first) pick within them.
//   vld_msk_lp = indices 0 .. winner_reg            (searched second)
//   vld_msk_hp = indices winner_reg+1 .. NUMREQS-1  (searched first)
// so after client k wins, the search order is k+1, k+2, ..., wrapping, k last.
// * gnt is one-hot (or zero) and only ever selects an asserted req bit.
// * winner_reg moves only when the grant is actually taken (rdy).
// * A waiting requester is passed over at most NUMREQS-1 times.
// ============================================================================
`include "atg_mmu_pkg.vh"
module atg_mmu_arb #(
    parameter N = `AMU_NCL
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [N-1:0] req,     // requesters
    input  wire         rdy,     // downstream accepts the granted request this cycle
    output wire [N-1:0] gnt      // one-hot grant
);
    localparam NUMREQS = N;
    localparam LOG_N   = (N > 1) ? $clog2(N) : 1;

    reg  [LOG_N-1:0] winner_reg;                 // index of the last request that was taken

    wire [N-1:0] vld_msk_lp = {NUMREQS{1'b1}} >> (NUMREQS - 1 - winner_reg);
    wire [N-1:0] vld_msk_hp = ~vld_msk_lp;

    wire [N-1:0]     gnt_hp, gnt_lp;
    wire [LOG_N-1:0] idx_hp, idx_lp;
    wire             vld_hp, vld_lp;
    rec_arbiter #(.N(N)) u_spe_hp (.req(req & vld_msk_hp), .grant_onehot(gnt_hp), .grant_index(idx_hp), .grant_valid(vld_hp));
    rec_arbiter #(.N(N)) u_spe_lp (.req(req & vld_msk_lp), .grant_onehot(gnt_lp), .grant_index(idx_lp), .grant_valid(vld_lp));

    assign gnt = vld_hp ? gnt_hp : gnt_lp;
    wire [LOG_N-1:0] gnt_idx = vld_hp ? idx_hp : idx_lp;

    always @(posedge clk) begin
        if (!rst_n)
            winner_reg <= LOG_N'(NUMREQS - 1);   // first search starts at index 0
        else if (rdy && (vld_hp || vld_lp))
            winner_reg <= gnt_idx;
    end
endmodule

// ----------------------------------------------------------------------------
// rec_arbiter -- recursive fixed-priority arbiter (lowest index wins)
// ----------------------------------------------------------------------------
module rec_arbiter #(
    parameter int N     = 8,
    parameter int LOG_N = (N > 1) ? $clog2(N) : 1
) (
    input  logic [N-1:0]     req,
    output logic [N-1:0]     grant_onehot,
    output logic [LOG_N-1:0] grant_index,
    output logic             grant_valid
);
    if (N == 1) begin : g_n1
        assign grant_onehot = req;
        assign grant_index  = '0;
        assign grant_valid  = req[0];
    end else if (N == 2) begin : g_n2
        assign grant_onehot[0] = req[0];
        assign grant_onehot[1] = req[1] & ~req[0];
        assign grant_index     = LOG_N'(~req[0] & req[1]);
        assign grant_valid     = |req;
    end else if (N == 3) begin : g_n3
        assign grant_onehot[0] = req[0];
        assign grant_onehot[1] = req[1] & ~req[0];
        assign grant_onehot[2] = req[2] & ~req[1] & ~req[0];
        assign grant_index     = req[0] ? LOG_N'(0) :
                                 req[1] ? LOG_N'(1) :
                                          LOG_N'(2);
        assign grant_valid     = |req;
    end else begin : g_split
        localparam int N_A   = N / 2;
        localparam int N_B   = N - N_A;
        localparam int LOG_A = $clog2(N_A);
        localparam int LOG_B = $clog2(N_B);
        logic [N_A-1:0]   gnt_A;
        logic [N_B-1:0]   gnt_B;
        logic [LOG_A-1:0] idx_A;
        logic [LOG_B-1:0] idx_B;
        logic             vld_A, vld_B;
        rec_arbiter #(.N(N_A)) arb_A (.req(req[N_A-1:0]), .grant_onehot(gnt_A), .grant_index(idx_A), .grant_valid(vld_A));
        rec_arbiter #(.N(N_B)) arb_B (.req(req[N-1:N_A]), .grant_onehot(gnt_B), .grant_index(idx_B), .grant_valid(vld_B));
        assign grant_onehot = {gnt_B & {N_B{~vld_A}}, gnt_A};
        assign grant_index  = vld_A ? LOG_N'(idx_A) : LOG_N'(N_A) + LOG_N'(idx_B);
        assign grant_valid  = vld_A | vld_B;
    end
endmodule
