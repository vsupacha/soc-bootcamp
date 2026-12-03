`timescale 1ns/1ps
// Simulate the hardware top level and decode its UART output (prints the first 3 shmoo rows).
// Run: iverilog -g2005 -o top.vvp sim/tb_top.v rtl/top.v rtl/i2c_tester.v rtl/ads1115_model.v rtl/uart_tx.v ; vvp -n top.vvp
module tb_top;
    reg clk = 0; always #18.5185 clk = ~clk;
    wire led, tx;
    top dut (.clk(clk), .led(led), .tx(tx));

    real bit_ns = 1e9 / 115200.0;
    integer i, lines = 0; reg [7:0] b;
    initial begin
        forever begin
            @(negedge tx); #(bit_ns * 1.5);
            for (i = 0; i < 8; i = i + 1) begin b[i] = tx; #(bit_ns); end
            if (b == 8'h0A) begin lines = lines + 1; $display(""); if (lines == 3) $finish; end
            else if (b != 8'h0D) $write("%c", b);
        end
    end
endmodule
