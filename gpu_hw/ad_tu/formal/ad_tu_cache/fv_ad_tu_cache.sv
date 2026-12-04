// fv_ad_tu_cache (ADDR_W 10, 8-byte lines, 64 bytes: 2 sets x 4 ways, 2 MSHR entries), with a memory that answers
// only the requests in flight, any order and latency, with the line's own pattern (word j of line a = {a, j}):
//   every pass comes out with, in each slot: the memory word at its address when the slot is fetched, the
//   border texel when it is a border slot, 0 otherwise; and the passed-through fields unchanged
//   requests hold until taken (ad_common's ad_amb_client_props: valid, line, tag); passes hold until taken;
//   a tag is never reused while its request is in flight; a line is never held in two ways (AD_FV_TC)
module fv_ad_tu_cache (input wire clk);
    localparam AW = 10, LB = 8, LS = 3, TC = 64, NM = 2;
    (* anyseq *) reg rst_n, inv, ta_valid, tc_ready, req_ready, rsp_valid, ta_last;
    (* anyseq *) reg [511:0] ta_addr; (* anyseq *) reg [127:0] ta_wts, ta_value; (* anyseq *) reg [15:0] ta_tag, ta_bord;
    (* anyseq *) reg [3:0] ta_mask; (* anyseq *) reg [18:0] ta_ctl; (* anyseq *) reg [7:0] rsp_tag;
    wire busy, ta_ready, tc_valid, tc_last, req_valid, req_write; wire [511:0] tc_texels;
    wire [127:0] tc_wts, tc_value; wire [15:0] tc_tag, tc_bord; wire [3:0] tc_mask; wire [18:0] tc_ctl;
    wire [AW-LS-1:0] req_line; wire [LB-1:0] req_be; wire [LB*8-1:0] req_wdata; wire [7:0] req_tag;
    reg  [LB*8-1:0] rsp_rdata;
    ad_tu_cache #(.ADDR_W(AW), .LINE_BYTES(LB), .LINE_SHIFT(LS), .TC_BYTES(TC), .NMSHR(NM)) dut (
        .clk(clk), .rst_n(rst_n), .inv(inv), .busy(busy), .ta_valid(ta_valid), .ta_ready(ta_ready), .ta_addr(ta_addr),
        .ta_wts(ta_wts), .ta_tag(ta_tag), .ta_mask(ta_mask), .ta_bord(ta_bord), .ta_ctl(ta_ctl), .ta_value(ta_value),
        .ta_last(ta_last), .tc_valid(tc_valid), .tc_ready(tc_ready), .tc_texels(tc_texels), .tc_wts(tc_wts),
        .tc_tag(tc_tag), .tc_mask(tc_mask), .tc_bord(tc_bord), .tc_ctl(tc_ctl), .tc_value(tc_value), .tc_last(tc_last),
        .req_valid(req_valid), .req_ready(req_ready), .req_write(req_write), .req_line(req_line), .req_be(req_be),
        .req_wdata(req_wdata), .req_tag(req_tag), .rsp_valid(rsp_valid), .rsp_write(1'b0), .rsp_tag(rsp_tag),
        .rsp_rdata(rsp_rdata), .rsp_error(1'b0));
    // ---- the AMB client properties (shared with every AMB client's harness) ----
    wire [4:0] amb_out_unused;
    ad_amb_client_props #(.LINE_BYTES(LB), .LINE_W(AW - LS)) u_amb (.clk(clk), .rst_n(rst_n), .req_valid(req_valid),
        .req_ready(req_ready), .req_write(req_write), .req_line(req_line), .req_be(req_be), .req_wdata(req_wdata),
        .req_tag(req_tag), .rsp_valid(rsp_valid), .outstanding(amb_out_unused));
    // ---- memory: the requests in flight by tag ----
    reg [NM-1:0] ov; reg [AW-LS-1:0] ol [0:NM-1];
    always @(*) begin
        rsp_rdata = {{24'b0, ol[rsp_tag[0]], 1'b1}, {24'b0, ol[rsp_tag[0]], 1'b0}};   // word j = {line, j}
    end
    // ---- the expected pass ----
    reg init = 1'b1, have; reg [511:0] ex_t; reg [127:0] ex_w, ex_v; reg [15:0] ex_tag, ex_b; reg [3:0] ex_m;
    reg [18:0] ex_c; reg ex_l; reg rq_hold; reg [AW-LS-1:0] rq_line; reg [7:0] rq_tag;
    integer s;
    reg [511:0] want; reg [31:0] a, btx;
    always @(*) begin
        btx = !ta_ctl[8] ? ((ta_ctl[7:6] == 2'd2) ? 32'hFFFF_FFFF : (ta_ctl[7:6] == 2'd1) ? 32'hFF00_0000 : 32'd0)
            : ta_ctl[1] ? ((ta_ctl[7:6] == 2'd2) ? 32'h3F80_0000 : 32'd0) : ((ta_ctl[7:6] == 2'd2) ? 32'h00FF_FFFF : 32'd0);
        for (s = 0; s < 16; s = s + 1) begin
            a = ta_addr[32*s +: 32];
            want[32*s +: 32] = (ta_ctl[2] || !ta_mask[s / 4] || (!ta_ctl[0] && (s % 4) != 0)) ? 32'd0
                             : ta_bord[s] ? btx : {24'b0, a[AW-1:LS], a[2]};
        end
    end
    always @(*) begin
        if (init) assume (!rst_n);
        for (s = 0; s < 16; s = s + 1) assume (ta_addr[32*s + AW +: 32 - AW] == 0);
        if (rst_n) assume (!rsp_valid || (rsp_tag < NM && ov[rsp_tag[0]]));
`ifndef FV_NODUP_ONLY
        if (rst_n && !init) begin
            assert (!req_write);
            if (tc_valid) begin
                assert (have);
                assert (tc_texels == ex_t && tc_wts == ex_w && tc_value == ex_v && tc_tag == ex_tag &&
                        tc_bord == ex_b && tc_mask == ex_m && tc_ctl == ex_c && tc_last == ex_l);
            end
            if (req_valid) assert (req_tag < NM && (!ov[req_tag[0]] || (rsp_valid && rsp_tag == req_tag)));
        end
`endif
    end
    always @(posedge clk) begin
        init <= 1'b0;
        rq_hold <= rst_n && req_valid && !req_ready; rq_line <= req_line; rq_tag <= req_tag;
        if (!rst_n) begin ov <= 0; have <= 1'b0; end
        else begin
            if (rsp_valid) ov[rsp_tag[0]] <= 1'b0;
            if (req_valid && req_ready) begin ov[req_tag[0]] <= 1'b1; ol[req_tag[0]] <= req_line; end
            if (ta_valid && ta_ready) begin
                have <= 1'b1; ex_t <= want; ex_w <= ta_wts; ex_v <= ta_value; ex_tag <= ta_tag; ex_b <= ta_bord;
                ex_m <= ta_mask; ex_c <= ta_ctl; ex_l <= ta_last;
            end
            if (tc_valid && tc_ready) have <= 1'b0;
        end
    end
endmodule
