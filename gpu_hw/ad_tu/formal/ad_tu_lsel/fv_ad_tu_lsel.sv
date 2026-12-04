// fv_ad_tu_lsel: the level is inside the image, gather and magnification read level 0, the second level of
// mip linear only with a weight and inside the image, unnormalized coordinates have λ' = 0, the query's level
// is clamped, explicit texf levels are kept, and linear filtering only where the sampler allows it.
module fv_ad_tu_lsel (input wire [1:0] op, input wire qlod, unn, gather, filt, miplin, mag_lin, min_lin, pas1,
                      input wire [31:0] cw0, cw2, input wire [16:0] lam_q, input wire [12:0] sbias,
                      input wire [11:0] minlod, maxlod, input wire [3:0] maxl);
    wire [3:0] lvl; wire lin; wire [7:0] fl; wire [15:0] lamp, dq;
    ad_tu_lsel dut (.op(op), .qlod(qlod), .unn(unn), .gather(gather), .filt(filt), .miplin(miplin),
                    .mag_lin(mag_lin), .min_lin(min_lin), .pas1(pas1), .cw0(cw0), .cw2(cw2), .lam_q(lam_q),
                    .sbias(sbias), .minlod(minlod), .maxlod(maxlod), .maxl(maxl),
                    .lvl(lvl), .lin(lin), .fl(fl), .lamp(lamp), .dq(dq));
    always @(*) begin
        // the environment ad_tu_addr gives
        assume (maxl <= 4'd12);
        assume (!gather || op == 2'd0);
        assume (!qlod || op == 2'd1);
        assume (!miplin || (filt && !gather && !unn));
        assume (!mag_lin || filt);
        assume (!min_lin || filt);
        assume (!pas1 || miplin);
        if (op != 2'd3) assert (lvl <= maxl);
        if (op == 2'd3) assert (lvl == ((cw0 > 32'd15) ? 4'd15 : cw0[3:0]));
        if (op == 2'd2 && !cw2[31] && cw2 <= {28'b0, maxl}) assert (lvl == cw2[3:0]);
        if (gather) assert (lvl == 4'd0 && lin);
        if (fl != 8'd0) assert (miplin && lvl <= maxl && (lvl != 4'd0 || !pas1) && op <= 2'd1);
        if (unn) assert (lamp == 16'd0);
        assert (dq <= {4'b0, maxl, 8'b0});
        if (lin && !gather) assert (filt && (mag_lin || min_lin) && op <= 2'd1);
    end
endmodule
