// UART transmitter, 8N1, baud from a 32-bit NCO (INC = baud / f_clk * 2^32).
// Default INC: 115200 baud at 27 MHz (truncated; -0.04 ppm from INC, the crystal tolerance dominates).
module uart_tx #(parameter [31:0] INC = 32'd18325193) (
    input  wire       clk,
    input  wire       start,      // 1-cycle pulse while !busy
    input  wire [7:0] data,
    output reg        busy = 1'b0,
    output wire       tx
);
    reg [31:0] acc = 32'd0;
    reg        tick = 1'b0;
    always @(posedge clk) {tick, acc} <= {1'b0, acc} + {1'b0, INC};

    reg [9:0] sh = 10'h3FF;
    reg [3:0] nb = 4'd0;
    reg [7:0] dbuf = 8'd0;
    always @(posedge clk) begin
        if (start && !busy) begin busy <= 1'b1; dbuf <= data; end
        if (tick) begin
            if (nb != 4'd0) begin
                sh <= {1'b1, sh[9:1]}; nb <= nb - 4'd1;
                if (nb == 4'd1) busy <= 1'b0;          // stop bit has been on the line for one bit time
            end else if (busy) begin
                sh <= {1'b1, dbuf, 1'b0}; nb <= 4'd10; // load on a tick so the start bit is a full bit
            end
        end
    end
    assign tx = sh[0];
endmodule
