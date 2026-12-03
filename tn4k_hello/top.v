// Blink + UART TX "Hello\r\n" at 115200 using fractional (NCO) baud generator
module top(input clk, input rst_n, output reg led, output tx);
  // 27 MHz -> 115200 baud: INC = 115200/27e6 * 2^32
  localparam [31:0] INC = 32'd18325193;
  reg [31:0] acc = 0; reg tick = 0;
  always @(posedge clk) {tick, acc} <= {1'b0, acc} + INC;
  reg [24:0] cnt = 0;
  always @(posedge clk) cnt <= cnt + 1;          // free-running, used for UART burst gating
  // LED: 2 Hz blink -> toggle every 0.25 s = 27e6/4 = 6,750,000 cycles
  localparam [22:0] HALF = 23'd6_750_000 - 1;
  reg [22:0] bcnt = 0;
  always @(posedge clk) if (bcnt == HALF) begin bcnt <= 0; led <= ~led; end else bcnt <= bcnt + 1;
  reg [9:0] sh = 10'h3ff; reg [3:0] nb = 0; reg [2:0] idx = 0;
  reg [7:0] ch;
  always @* case (idx) 0:ch="H";1:ch="e";2:ch="l";3:ch="l";4:ch="o";5:ch=8'h0d;default:ch=8'h0a; endcase
  always @(posedge clk) if (tick) begin
    if (nb == 0) begin
      if (cnt[22:0] < 23'd256 || idx != 0) begin sh <= {1'b1, ch, 1'b0}; nb <= 10; idx <= (idx==6)?0:idx+1; end
    end else begin sh <= {1'b1, sh[9:1]}; nb <= nb - 1; end
  end
  assign tx = sh[0];
endmodule
