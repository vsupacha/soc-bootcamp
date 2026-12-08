// Simulation: run the real firmware, print what it sends on uart_tx, and drive the IRQ sources.
//   iverilog -g2012 -o tb.vvp tb_soc.v soc_top.v vendor/picorv32.v && vvp tb.vvp
// The timer period and the S1 debounce are shortened so that IRQs happen within the run.
`timescale 1ns/1ps
module tb_soc;
    localparam integer DIV = 8;                    // fast UART in simulation
    reg clk = 0;
    always #18.5 clk = ~clk;                       // ~27 MHz

    wire tx;
    reg  rx = 1, btn = 0;
    wire [5:0] leds;
    soc_top #(.CLK_HZ(DIV * 115_200), .DEB_BITS(4)) dut (.clk(clk), .btn(btn), .uart_rx(rx), .uart_tx(tx), .leds(leds));

    // UART monitor
    reg [7:0] c; integer i;
    initial forever begin
        @(negedge tx);
        repeat (DIV / 2) @(posedge clk);
        for (i = 0; i < 8; i = i + 1) begin
            repeat (DIV) @(posedge clk);
            c[i] = tx;
        end
        repeat (DIV) @(posedge clk);
        $write("%c", c);
    end

    task send(input [7:0] b);
        integer k;
        begin
            rx = 0; repeat (DIV) @(posedge clk);
            for (k = 0; k < 8; k = k + 1) begin rx = b[k]; repeat (DIV) @(posedge clk); end
            rx = 1; repeat (DIV) @(posedge clk);
        end
    endtask

    integer led_changes = 0;
    reg [5:0] last_leds = 6'h3F;
    always @(posedge clk) if (leds !== last_leds) begin led_changes = led_changes + 1; last_leds = leds; end

    initial begin
        repeat (150_000) @(posedge clk);           // banner done, timer started by firmware
        @(negedge clk);                            // away from the counter's own update
        dut.timer_load = 5000;                     // ~185 us per tick instead of 0.25 s
        dut.timer_cnt  = 5000;
        repeat (60_000) @(posedge clk);
        send("A"); send("b"); send("7");           // back to back: RX FIFO + UART_RX IRQ
        repeat (20_000) @(posedge clk);
        btn = 1; repeat (200) @(posedge clk); btn = 0;   // one S1 press -> BTN IRQ
        repeat (20_000) @(posedge clk);
        send("i");
        repeat (40_000) @(posedge clk);
        $display("\n[tb] led changes=%0d trap=%b irq_en=%b", led_changes, dut.trap, dut.irq_en);
        if (dut.trap)          $display("[tb] FAIL: CPU trapped");
        if (led_changes < 10)  $display("[tb] FAIL: timer IRQ is not advancing the LEDs");
        $finish;
    end
endmodule
