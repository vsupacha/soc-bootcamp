`timescale 1ns/1ps

module p01_blink_tb;
    localparam integer HALF_CYCLES = 4;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    wire led;
    reg expected_led;
    integer cycle;

    blink_counter #(.HALF_CYCLES(HALF_CYCLES)) dut (
        .clk   (clk),
        .rst_n (rst_n),
        .led   (led)
    );

    // Nominal 27 MHz, with half-period rounded to 1 ps.
    always #18.519 clk = ~clk;

    initial begin
        $dumpfile("p01_blink.vcd");
        $dumpvars(0, p01_blink_tb);

        repeat (2) @(posedge clk);
        @(negedge clk);
        if (led !== 1'b0)
            $fatal(1, "Reset did not clear LED");
        rst_n = 1'b1;

        for (cycle = 1; cycle <= 6 * HALF_CYCLES; cycle = cycle + 1) begin
            @(posedge clk);
            #0.001; // Sample after the DUT's nonblocking assignments.
            expected_led = (cycle / HALF_CYCLES) % 2;
            if (led !== expected_led)
                $fatal(1, "Cycle %0d: expected LED=%b, got %b",
                       cycle, expected_led, led);
        end

        $display("PASS: LED toggles every %0d clock cycles", HALF_CYCLES);
        $finish;
    end
endmodule
