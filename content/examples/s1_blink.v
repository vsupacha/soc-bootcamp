module blink_counter #(
    parameter [22:0] HALF_CYCLES = 23'd6_750_000
) (
    input  wire clk,
    input  wire rst_n,
    output reg  led
);
    reg [22:0] count;
    wire hit_limit;

    assign hit_limit = (count == HALF_CYCLES - 23'd1);

    always @(posedge clk) begin
        if (!rst_n) begin
            count <= 23'd0;
            led   <= 1'b0;
        end else if (hit_limit) begin
            count <= 23'd0;
            led   <= ~led;
        end else begin
            count <= count + 23'd1;
        end
    end
endmodule
