// Tang Nano 20K LED test: 27 MHz clock on pin 4, six active-low LEDs on pins 15-20.
// Sequence, 0.25 s per step: LED0, LED1, ... LED5 one at a time, then all six on, then all off.
// A walking light shows the pin order; the all-on / all-off steps confirm the polarity.
module top (
    input  wire       clk,      // 27 MHz
    output wire [5:0] leds      // active-low
);
    localparam integer STEP = 27_000_000 / 4;

    reg [22:0] cnt  = 0;
    reg [2:0]  step = 0;        // 0..5 = single LED, 6 = all on, 7 = all off

    always @(posedge clk) begin
        if (cnt == STEP - 1) begin
            cnt  <= 0;
            step <= step + 1'b1;
        end else
            cnt <= cnt + 1'b1;
    end

    reg [5:0] on;               // 1 = lit
    always @* begin
        case (step)
            3'd6:    on = 6'b111111;
            3'd7:    on = 6'b000000;
            default: on = 6'b000001 << step;
        endcase
    end

    assign leds = ~on;
endmodule
