// ad_tu_lsel -- a lane's λ', λ and the level it reads (stage A of ad_tu_addr; combinational).
// Spec: spec/gpu/tu/ad_tu_lsel.md.  Model: tumodel.lsel.  Child: ad_tu_fx32.
//   λ0  : texl sat(fx(lod, 8));  texb sat(λq + sat(fx(bias, 8)));  texqlod λq;  others 0
//   λ'  = sat(λ0 + mipLodBias);  λ = max(min(λ', maxLod), minLod)  (0 for unnormalized coordinates)
//   level: texsz min(word 0, 15); texf clamp(word 2, 0, LEVELS-1); gather 0; λ > 0: mip linear
//          d = λ >> 8 (level d, or d + 1 in the second-level passes, weight λ & 255; d >= LEVELS-1: the
//          last level alone), mip nearest min((λ + 127) >> 8, LEVELS-1); λ <= 0: level 0.
//   lin : gather 1; λ > 0 the MIN filter; else the MAG filter (both 0 unless filtering is allowed).
// Mutation: MUT_TU_LSEL_NOCLAMP.
module ad_tu_lsel (                                                                                             // module header: parameters, then ports
    input  wire [1:0]  op,                         // 0 texl, 1 texb, 2 texf, 3 texsz
    input  wire        qlod,                       // texb's query (texqlod): λ0 = λq
    input  wire        unn,                        // unnormalized coordinates: λ' = λ = 0
    input  wire        gather,                     // texl gather: level 0, bilinear
    input  wire        filt,                       // filtering allowed (not a depth format)
    input  wire        miplin,                     // mip linear (allowed, not gather, not unnormalized)
    input  wire        mag_lin,                    // MAG filter linear (and allowed)
    input  wire        min_lin,                    // MIN filter linear (and allowed)
    input  wire        pas1,                       // the second-level pass of mip linear
    input  wire [31:0] cw0,                        // lane word 0 (texsz: the level)
    input  wire [31:0] cw2,                        // lane word 2 (texl lod, texb bias, texf level)
    input  wire [16:0] lam_q,                      // the quad's λq (texb), signed, 8 fraction bits
    input  wire [12:0] sbias,                      // mipLodBias, signed 5.8
    input  wire [11:0] minlod,                     // minLod, unsigned 4.8
    input  wire [11:0] maxlod,                     // maxLod, unsigned 4.8
    input  wire [3:0]  maxl,                       // LEVELS - 1 (0..12)
    output reg  [3:0]  lvl,                        // the level read
    output reg         lin,                        // bilinear footprint
    output reg  [7:0]  fl,                         // the second level's weight (mip linear)
    output wire [15:0] lamp,                       // λ' (signed), for texqlod
    output wire [15:0] dq                          // clamp(λ, 0, (LEVELS-1) * 256), for texqlod
);
    wire [31:0] fx;                                // floor(word 2 * 256), saturated
    ad_tu_fx32 u_fx (.f(cw2), .sh(5'd8), .q(fx));  // the lod or bias as 8-fraction-bit fixed point             // u_fx ad_tu_fx32: f, sh, q
    // sat16 of the conversion
    wire signed [31:0] fxs = fx;                   // signed view
    wire signed [16:0] fx16 = (fxs >  32'sd32767) ? 17'sd32767       // saturate high
                            : (fxs < -32'sd32768) ? -17'sd32768      // saturate low
                            : fxs[16:0];                             // in range
    // texb: λq + sat16(bias), saturated
    wire signed [17:0] tb  = $signed({lam_q[16], lam_q}) + $signed({fx16[16], fx16});                           // texb: λq + sat(bias)
    wire signed [16:0] tb16 = (tb > 18'sd32767) ? 17'sd32767 : (tb < -18'sd32768) ? -17'sd32768 : tb[16:0];     // saturated to 16 bits
    wire signed [16:0] l0  = (op == 2'd0) ? fx16                     // texl: the explicit lod
                           : (op == 2'd1) ? (qlod ? $signed(lam_q) : tb16)   // texb (texqlod: λq alone)
                           : 17'sd0;                                 // texf, texsz: unused
    wire signed [17:0] lb  = $signed({l0[16], l0}) + $signed({{5{sbias[12]}}, sbias});   // + mipLodBias
    wire signed [16:0] lp  = (lb > 18'sd32767) ? 17'sd32767 : (lb < -18'sd32768) ? -17'sd32768 : lb[16:0];      // λ' saturated to 16 bits
    wire signed [16:0] mx  = $signed({5'b0, maxlod});                // maxLod as signed
    wire signed [16:0] mn  = $signed({5'b0, minlod});                // minLod as signed
    wire signed [16:0] lmx = (lp < mx) ? lp : mx;                    // min(λ', maxLod)
    wire signed [16:0] lc  = (lmx > mn) ? lmx : mn;                  // max(., minLod): minLod wins
    wire signed [16:0] lam = unn ? 17'sd0 : lc;                      // λ
    assign lamp = unn ? 16'd0 : lp[15:0];                            // λ' (16-bit two's complement)
    wire [12:0] mxq = {1'b0, maxl, 8'b0};                            // (LEVELS - 1) * 256
    assign dq = lam[16] ? 16'd0                                      // negative: 0
              : (lam[15:0] > {3'b0, mxq}) ? {3'b0, mxq}              // above the last level
              : lam[15:0];                                           // inside
    wire        pos  = !lam[16] && (lam != 17'sd0);                  // λ > 0: minification
    wire [7:0]  d    = lam[15:8];                                    // λ >> 8 (λ > 0: 0..127)
    wire [16:0] rn   = lam + 17'd127;                                // λ + 127
    wire [8:0]  dn   = rn[16:8];                                     // (λ + 127) >> 8 (λ > 0)
    wire signed [32:0] l2 = $signed({cw2[31], cw2});                 // texf's level, signed
    always @(*) begin                                                                                           // combinational block
        fl  = 8'd0;                                                  // no second level by default
        lin = 1'b0;                                                  // nearest by default
        if (op == 2'd3)                                              // texsz: word 0 as unsigned, <= 15
            lvl = (cw0 > 32'd15) ? 4'd15 : cw0[3:0];                                                            // texsz: at most 15
        else if (op == 2'd2)                                         // texf: word 2 clamped to the levels
            lvl = (l2 < 33'sd0) ? 4'd0 : (l2 > $signed({29'b0, maxl})) ? maxl : cw2[3:0];                       // texf: clamp(word 2, 0, LEVELS-1)
        else if (gather) begin                                       // gather: level 0, bilinear
            lvl = 4'd0;                                                                                         // level 0
            lin = 1'b1;                                                                                         // bilinear
        end else if (pos) begin                                      // minification
            lin = filt & min_lin;                                    // the MIN filter
            if (miplin) begin                                        // mip linear
                if ({1'b0, d} >= {5'b0, maxl})                       // at or past the last level
                    lvl = maxl;                                      // the last level alone
                else begin                                                                                      // below the last level
                    lvl = d[3:0] + {3'b0, pas1};                     // level d, or d + 1 in the second pass
                    fl  = lam[7:0];                                  // weight of the second level
                end
            end else                                                 // mip nearest: round to nearest level
`ifdef MUT_TU_LSEL_NOCLAMP                                                                                      // mutation build only (see the header)
                lvl = dn[3:0];                                       // mutation: not clamped to the levels
`else
                lvl = (dn > {5'b0, maxl}) ? maxl : dn[3:0];                                                     // mip nearest, clamped to the last level
`endif
        end else begin                                               // magnification                           // normal operation
            lvl = 4'd0;                                              // level 0
            lin = filt & mag_lin;                                    // the MAG filter
        end
    end
endmodule
