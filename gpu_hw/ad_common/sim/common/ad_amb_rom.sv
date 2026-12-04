// ad_amb_rom -- read-only AMB test memory whose contents are a formula (common simulation model):
//   word at byte address a = (a >> 2) * 0x9E3779B1
// so any address range can be read without a backing array, and a reference model computes the same
// values (tumodel.mem_word).  Requests are accepted with probability ACCEPT % a cycle, answered after
// 1 + random(MAXLAT) cycles, out of order (any due request may answer first), up to MAXQ outstanding.
// With ERR = 1 a line whose 64-byte block b has ((b * 0x9E3779B1) >> 24) & 255 == 0x5A answers rsp_error
// (data 0); the predicate does not depend on LINE_BYTES.  Writes are answered (rsp_write) and ignored.
// Counts: n_reads, max_out (the largest number of requests outstanding at once).
`timescale 1ns/1ps
module ad_amb_rom #(
    parameter LINE_BYTES = 32,                     // line size
    parameter LINE_SHIFT = 5,                      // log2(LINE_BYTES)
    parameter ADDR_W     = 32,                     // address width
    parameter MAXQ       = 16,                     // outstanding requests
    parameter MAXLAT     = 40,                     // largest extra latency
    parameter ACCEPT     = 60,                     // % of cycles a request can be accepted
    parameter ERR        = 0                       // inject errors
) (
    input  wire                         clk,
    input  wire                         rst_n,
    input  wire                         req_valid,
    output reg                          req_ready,
    input  wire                         req_write,
    input  wire [ADDR_W-LINE_SHIFT-1:0] req_line,
    input  wire [LINE_BYTES-1:0]        req_be,
    input  wire [LINE_BYTES*8-1:0]      req_wdata,
    input  wire [7:0]                   req_tag,
    output reg                          rsp_valid,
    output reg                          rsp_write,
    output reg  [7:0]                   rsp_tag,
    output reg  [LINE_BYTES*8-1:0]      rsp_rdata,
    output reg                          rsp_error
);
    reg  [ADDR_W-LINE_SHIFT-1:0] pl [0:MAXQ-1];    // pending: line
    reg  [7:0]   pt [0:MAXQ-1];                    // tag
    reg          pw [0:MAXQ-1];                    // a write
    reg          pv [0:MAXQ-1];                    // slot used
    integer      pdue [0:MAXQ-1];                  // cycle it may answer
    integer      cyc = 0, n_reads = 0, max_out = 0, nout, i, j, s, pick;
    function automatic [31:0] word(input [31:0] a);
        word = (a >> 2) * 32'h9E37_79B1;
    endfunction
    function automatic bad(input [31:0] a);
        reg [31:0] h;
        begin h = (a >> 6) * 32'h9E37_79B1; bad = (ERR != 0) && (h[31:24] == 8'h5A); end
    endfunction
    always @(posedge clk) begin
        cyc <= cyc + 1;
        rsp_valid <= 1'b0;
        if (!rst_n) begin
            req_ready <= 1'b0;
            for (i = 0; i < MAXQ; i = i + 1) pv[i] = 1'b0;
        end else begin
            // accept
            if (req_valid && req_ready) begin
                s = -1;
                for (i = 0; i < MAXQ; i = i + 1) if (!pv[i] && s < 0) s = i;
                pv[s] = 1'b1; pl[s] = req_line; pt[s] = req_tag; pw[s] = req_write;
                pdue[s] = cyc + 1 + ($urandom % MAXLAT);
                if (!req_write) n_reads = n_reads + 1;
            end
            nout = 0;
            for (i = 0; i < MAXQ; i = i + 1) if (pv[i]) nout = nout + 1;
            if (nout > max_out) max_out = nout;
            // answer one due request, starting the search at a random slot (out of order)
            pick = -1; s = $urandom % MAXQ;
            for (j = 0; j < MAXQ; j = j + 1) begin
                i = (s + j) % MAXQ;
                if (pick < 0 && pv[i] && pdue[i] <= cyc) pick = i;
            end
            if (pick >= 0) begin
                rsp_valid <= 1'b1; rsp_write <= pw[pick]; rsp_tag <= pt[pick];
                rsp_error <= !pw[pick] && bad({pl[pick], {LINE_SHIFT{1'b0}}});
                for (j = 0; j < LINE_BYTES / 4; j = j + 1)
                    rsp_rdata[32*j +: 32] <= bad({pl[pick], {LINE_SHIFT{1'b0}}}) ? 32'd0
                                           : word({pl[pick], {LINE_SHIFT{1'b0}}} + 4 * j);
                pv[pick] = 1'b0;
                nout = nout - 1;
            end
            req_ready <= (nout < MAXQ - 1) && (($urandom % 100) < ACCEPT);
        end
    end
endmodule
