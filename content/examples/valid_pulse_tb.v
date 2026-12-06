`timescale 1ns/1ps

// One valid pulse for each rising edge of a synchronous request.
module valid_pulse (
    input  wire clk,
    input  wire rst_n,
    input  wire req,
    output reg  valid
);
    reg req_prev;

    always @(posedge clk) begin
        if (!rst_n) begin
            req_prev <= 1'b0;
            valid <= 1'b0;
        end else begin
            req_prev <= req;
            valid <= req & ~req_prev;
        end
    end
endmodule

module valid_pulse_tb;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg req = 1'b0;
    wire valid;

    valid_pulse dut (.clk(clk), .rst_n(rst_n), .req(req), .valid(valid));
    always #5 clk = ~clk;

    task check_cycle(input integer cycle, input reg request, input reg expected_valid);
        begin
            @(negedge clk);
            rst_n = 1'b1;
            req = request;
            @(posedge clk);
            #0.001; // Check after the nonblocking update.
            $display("Cycle %0d: req=%b valid=%b expected=%b",
                     cycle, req, valid, expected_valid);
            if (valid !== expected_valid)
                $fatal(1, "Cycle %0d: expected valid=%b, got %b",
                       cycle, expected_valid, valid);
        end
    endtask

    initial begin
        $dumpfile("valid_pulse.vcd");
        $dumpvars(0, valid_pulse_tb);
        @(posedge clk);
        #0.001;
        if (valid !== 1'b0) $fatal(1, "Reset did not clear valid");

        check_cycle(1, 0, 0);
        check_cycle(2, 1, 1);
        check_cycle(3, 1, 0);
        check_cycle(4, 1, 0);
        check_cycle(5, 0, 0);
        check_cycle(6, 1, 1);
        check_cycle(7, 1, 0);
        check_cycle(8, 0, 0);
        $display("PASS: valid is one clock wide on each request edge");
        $finish;
    end
endmodule
