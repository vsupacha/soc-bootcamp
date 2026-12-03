`timescale 1ns/1ps
// Testbench: I2C tester against the golden ADS1115 model on an ideal open-drain bus.
// Run:  iverilog -g2005 -o sim.vvp sim/tb.v rtl/i2c_tester.v rtl/ads1115_model.v ; vvp -n sim.vvp
module tb;
    reg clk = 0; always #18.5185 clk = ~clk;      // 27 MHz
    reg rst = 1;

    // tester controls
    reg        go = 0, mode = 0;
    reg [6:0]  addr = 7'h48;
    reg [1:0]  ptr = 2'd1;
    reg [15:0] wdata = 16'h0000, expected = 16'h8583;
    reg [15:0] t_low = 135, t_high = 135, t_su = 40, t_smp = 100, t_buf = 135;   // 100 kHz
    // model controls
    reg [15:0] tvd = 0, tsu_min = 0;

    wire t_scl_low, t_sda_low, m_sda_low, busy, done, pass, nack, setup_viol;
    wire [15:0] rdata, stretch;
    wire scl = ~t_scl_low;                        // ideal pull-up, wired-AND
    wire sda = ~(t_sda_low | m_sda_low);

    i2c_tester dut (.clk(clk), .rst(rst), .go(go), .mode(mode), .addr(addr), .ptr(ptr),
        .wdata(wdata), .expected(expected), .t_low(t_low), .t_high(t_high), .t_su(t_su),
        .t_smp(t_smp), .t_buf(t_buf), .scl_in(scl), .sda_in(sda), .scl_low(t_scl_low),
        .sda_low(t_sda_low), .busy(busy), .done(done), .pass(pass), .nack(nack),
        .rdata(rdata), .stretch_cycles(stretch));

    ads1115_model #(.ADDR(7'h48)) chip (.clk(clk), .rst(rst), .scl(scl), .sda(sda),
        .tvd(tvd), .tsu_min(tsu_min), .conv(16'h1234), .sda_low(m_sda_low), .setup_viol(setup_viol));

    integer errors = 0;

    task run;  // one transaction
        begin
            @(posedge clk) go <= 1; @(posedge clk) go <= 0;
            @(posedge done); @(posedge clk);
        end
    endtask

    task check(input [255:0] name, input exp_pass);
        begin
            run;
            $display("%-28s rdata=%h pass=%0d nack=%0d %s", name, rdata, pass, nack,
                     (pass == exp_pass) ? "OK" : "<-- UNEXPECTED");
            if (pass != exp_pass) errors = errors + 1;
        end
    endtask

    integer v, s, first, prev_first, k;
    integer tvds [0:4];

    initial begin
        tvds[0] = 0; tvds[1] = 10; tvds[2] = 20; tvds[3] = 40; tvds[4] = 80;
        repeat (5) @(posedge clk); rst = 0; repeat (5) @(posedge clk);

        $display("\n== 1. Functional checks (100 kHz, generous timing) ==");
        mode = 0; ptr = 1; expected = 16'h8583;              check("read config (reset)", 1);
        ptr = 2; expected = 16'h8000;                         check("read Lo_thresh", 1);
        ptr = 3; expected = 16'h7FFF;                         check("read Hi_thresh", 1);
        ptr = 0; expected = 16'h1234;                         check("read conversion", 1);
        mode = 1; ptr = 1; wdata = 16'h4483; expected = 16'hC483; check("write config + read back", 1);
        mode = 0; ptr = 1; expected = 16'hC483;               check("read config again", 1);
        addr = 7'h49; expected = 16'hC483;                    check("wrong address -> NACK", 0);
        if (!nack) begin $display("   expected NACK flag"); errors = errors + 1; end
        addr = 7'h48;

        $display("\n== 2. tVD measurement: sweep sample point, find first pass ==");
        mode = 0; ptr = 1; expected = 16'hC483; tsu_min = 0;
        for (k = 0; k < 5; k = k + 1) begin
            tvd = tvds[k]; first = -1;
            for (s = 0; s < 130 && first < 0; s = s + 1) begin
                t_smp = s; run;
                if (pass) first = s;
            end
            if (k == 0) prev_first = first;
            $display("model tvd=%3d cycles -> first passing t_smp=%3d  (measured tvd = %3d after calibration)",
                     tvd, first, first - prev_first);
            if (first - prev_first != tvd) errors = errors + 1;
        end
        tvd = 0; t_smp = 100;

        $display("\n== 3. Setup measurement: model needs tsu_min, sweep tester t_su ==");
        for (k = 0; k < 3; k = k + 1) begin
            tsu_min = (k == 0) ? 1 : (k == 1) ? 10 : 25;
            first = -1;
            for (s = 0; s < 60 && first < 0; s = s + 1) begin
                @(posedge clk) rst <= 1; @(posedge clk) rst <= 0;   // clear setup_viol and registers
                mode = 1; wdata = 16'h2AD5; expected = 16'hAAD5; t_su = s; run;
                if (pass && !setup_viol) first = s;
            end
            $display("model tsu_min=%3d cycles -> first passing t_su=%3d", tsu_min, first);
            if (first < 0) errors = errors + 1;
        end

        $display("\n== Result: %0d unexpected result(s) ==", errors);
        $finish;
    end

    initial begin #2_000_000_000; $display("TIMEOUT"); $finish; end
endmodule

