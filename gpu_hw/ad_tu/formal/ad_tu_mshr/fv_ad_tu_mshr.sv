// fv_ad_tu_mshr: a shadow of the entries (line, active, stale) kept from the interface alone; the MSHR's
// state equals it, no line is ever held by two live entries (merging), the lookup finds exactly the live
// entries of the line, the allocation takes a free entry, the count and full / empty agree.
//   a waiting request keeps its entry (the AMB tag) until taken
// Environment: a refill names an entry in flight; a waiting request keeps its line.
module fv_ad_tu_mshr #(parameter N = 4, parameter LW = 4) (input wire clk);
    localparam IW = $clog2(N);
    (* anyseq *) reg rst_n, inv, alloc_valid, alloc_wait, refill_valid, refill_error;
    (* anyseq *) reg [LW-1:0] check_line, alloc_line;
    (* anyseq *) reg [IW-1:0] refill_idx;
    wire check_hit, alloc_ready, alloc_merged, ready_valid, ready_error, ready_stale, empty, full;
    wire [IW-1:0] check_idx, alloc_idx, ready_idx; wire [LW-1:0] ready_line; wire [N-1:0] active; wire [IW:0] cnt;
    ad_tu_mshr #(.N(N), .LW(LW)) dut (.clk(clk), .rst_n(rst_n), .inv(inv), .check_line(check_line),
        .check_hit(check_hit), .check_idx(check_idx), .alloc_valid(alloc_valid), .alloc_line(alloc_line),
        .alloc_ready(alloc_ready), .alloc_idx(alloc_idx), .alloc_merged(alloc_merged), .alloc_wait(alloc_wait), .refill_valid(refill_valid),
        .refill_idx(refill_idx), .refill_error(refill_error), .ready_valid(ready_valid), .ready_line(ready_line),
        .ready_idx(ready_idx), .ready_error(ready_error), .ready_stale(ready_stale), .active(active),
        .active_count(cnt), .empty(empty), .full(full));
    reg [LW-1:0] sl [0:N-1]; reg [N-1:0] sa, ss; reg init = 1'b1;
    reg pw; reg [IW-1:0] pidx; reg [LW-1:0] pline;   // the previous cycle: waiting (not merged), its entry, line
    integer i, j, c;
    wire [N-1:0] rf = refill_valid ? ({{(N-1){1'b0}}, 1'b1} << refill_idx) : {N{1'b0}};
    wire take = alloc_valid && alloc_ready && !alloc_merged;
    always @(*) begin
        if (init) assume (!rst_n);
        if (rst_n) assume (!refill_valid || sa[refill_idx]);
        assume (!(alloc_wait && alloc_valid));
        if (pw) assume (alloc_line == pline && (alloc_wait || alloc_valid));
        if (rst_n && !init) begin
            assert (active == sa);
            c = 0; for (i = 0; i < N; i = i + 1) c = c + sa[i];
            assert (cnt == c); assert (empty == (sa == 0)); assert (full == (&sa));
            for (i = 0; i < N; i = i + 1) for (j = 0; j < N; j = j + 1)
                if (i != j && sa[i] && sa[j]) assert (sl[i] != sl[j]);
            for (i = 0; i < N; i = i + 1) if (sa[i] && !rf[i] && sl[i] == check_line) assert (check_hit);
            if (check_hit) assert (sa[check_idx] && !rf[check_idx] && sl[check_idx] == check_line);
            if (take) assert (!sa[alloc_idx] || rf[alloc_idx]);
            if (alloc_merged) assert (sa[alloc_idx] && !rf[alloc_idx] && sl[alloc_idx] == alloc_line);
            if (refill_valid) assert (ready_line == sl[refill_idx] && ready_stale == ss[refill_idx]);
            if (pw && !alloc_merged) assert (alloc_idx == pidx && alloc_ready);
        end
    end
    always @(posedge clk) begin
        init <= 1'b0;
        pw <= rst_n && alloc_wait && !alloc_merged && alloc_ready; pidx <= alloc_idx; pline <= alloc_line;
        if (!rst_n) begin sa <= 0; ss <= 0; end
        else begin
            sa <= (sa & ~rf) | (take ? ({{(N-1){1'b0}}, 1'b1} << alloc_idx) : {N{1'b0}});
            ss <= (inv ? (sa & ~rf) : (ss & ~rf)) & ~(take ? ({{(N-1){1'b0}}, 1'b1} << alloc_idx) : {N{1'b0}});
            if (take) sl[alloc_idx] <= alloc_line;
        end
    end
endmodule
