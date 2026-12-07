`ifndef VERILATOR
module testbench;
  reg [4095:0] vcdfile;
  reg clock;
`else
module testbench(input clock, output reg genclock);
  initial genclock = 1;
`endif
  reg genclock = 1;
  reg [31:0] cycle = 0;
  reg [0:0] PI_s;
  reg [2:0] PI_m;
  reg [1:0] PI_rs;
  reg [0:0] PI_es;
  reg [23:0] PI_v;
  ad_fp_rounding_fv UUT (
    .s(PI_s),
    .m(PI_m),
    .rs(PI_rs),
    .es(PI_es),
    .v(PI_v)
  );
`ifndef VERILATOR
  initial begin
    if ($value$plusargs("vcd=%s", vcdfile)) begin
      $dumpfile(vcdfile);
      $dumpvars(0, testbench);
    end
    #5 clock = 0;
    while (genclock) begin
      #5 clock = 0;
      #5 clock = 1;
    end
  end
`endif
  initial begin
`ifndef VERILATOR
    #1;
`endif

    // state 0
    PI_s = 1'b0;
    PI_m = 3'b011;
    PI_rs = 2'b01;
    PI_es = 1'b0;
    PI_v = 24'b111111111111111111111111;
  end
  always @(posedge clock) begin
    genclock <= cycle < 0;
    cycle <= cycle + 1;
  end
endmodule
