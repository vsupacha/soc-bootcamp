`timescale 1ns/1ps
module tb;
  reg clk=0; always #18.5185 clk=~clk;   // 27 MHz
  wire tx, led; top dut(.clk(clk), .rst_n(1'b1), .led(led), .tx(tx));
  real bit_ns = 1e9/115200.0; integer i, n=0; reg [7:0] b;
  initial begin
    repeat (14) begin
      @(negedge tx); #(bit_ns*1.5);
      for (i=0;i<8;i=i+1) begin b[i]=tx; #(bit_ns); end
      if (b>=32) $write("%c", b); else $write("<%0h>", b);
    end
    $display(""); $finish;
  end
endmodule
