// Testbench: 07_pattern vector engine. Loopback self-test, I2C read of the golden ADS1115 model
// from bit-pattern vectors, recorded waveform, and a tVD sweep by moving the sampling phase.
`timescale 1ns/1ps
module tb_pattern;
    reg clk = 0, rst_n = 0;
    always #18.518 clk = ~clk;                       // 27 MHz
    reg psel = 0, penable = 0, pwrite = 0;
    reg [7:0] paddr = 0; reg [31:0] pwdata = 0;
    wire [31:0] prdata;
    wire c0l, c1l, c2l, c3l, irq, m_sda_low, viol;
    reg  [15:0] tvd = 0;
    wire scl = ~c0l;
    wire sda = ~(c1l | m_sda_low);
    integer errors = 0;

    pattern_apb u_pat (.pclk(clk), .rst_n(rst_n), .psel(psel), .penable(penable), .pwrite(pwrite),
        .paddr(paddr), .pwdata(pwdata), .pstrb(4'hF), .prdata(prdata), .pready(), .pslverr(), .irq(irq),
        .ch0_low(c0l), .ch0_in(scl), .ch1_low(c1l), .ch1_in(sda),
        .ch2_low(c2l), .ch2_in(1'b1), .ch3_low(c3l), .ch3_in(1'b1));
    ads1115_model #(.ADDR(7'h48)) u_chip (.clk(clk), .rst(~rst_n), .scl(scl), .sda(sda), .tvd(tvd),
        .tsu_min(16'd0), .conv(16'h1234), .sda_low(m_sda_low), .setup_viol(viol));

    task wr(input [7:0] a, input [31:0] d); begin
        @(posedge clk); psel <= 1; pwrite <= 1; paddr <= a; pwdata <= d;
        @(posedge clk); penable <= 1;
        @(posedge clk); psel <= 0; penable <= 0; pwrite <= 0; end endtask
    task rd(input [7:0] a, output [31:0] d); begin
        @(posedge clk); psel <= 1; pwrite <= 0; paddr <= a;
        @(posedge clk); penable <= 1;
        @(posedge clk); d = prdata; psel <= 0; penable <= 0; end endtask

    reg [7:0] vec [0:1023];
    integer n;
    task load(input [8*64-1:0] fname); integer i, fd, r; reg [7:0] w; begin
        fd = $fopen(fname, "r"); n = 0;
        r = $fscanf(fd, "%h", w);
        while (r == 1 && n < 1024) begin vec[n] = w; n = n + 1; r = $fscanf(fd, "%h", w); end
        $fclose(fd);
        wr(8'h18, 0);
        for (i = 0; i < n; i = i + 1) wr(8'h1C, vec[i]);
        wr(8'h10, 0); wr(8'h14, n);
    end endtask
    task run(output [31:0] st, output [31:0] fails, output [31:0] ff); begin
        wr(8'h08, 32'h2); wr(8'h04, 32'h1);
        st = 1; while (!st[1]) rd(8'h08, st);
        rd(8'h24, fails); rd(8'h28, ff);
    end endtask

    integer i, s, t, first_ok; reg [31:0] st, fl, ff, d;
    reg [511:0] wscl, wsda;
    initial begin
        repeat (5) @(posedge clk); rst_n = 1;
        rd(8'h00, d); $display("ID = %h (%s)", d, d == 32'h50415447 ? "ok" : "FAIL"); if (d != 32'h50415447) errors = errors + 1;

        // ---- A: loopback self-test (ch0 <-> ch1 crossed), 4 steps incl. one deliberate mismatch
        wr(8'h04, 32'h4);                                 // LOOP
        wr(8'h18, 0); wr(8'h1C, 8'h50 | 2'd0 | (2'd2 << 2));   // ch0 D0, ch1 E0  -> pass
                      wr(8'h1C, 8'h50 | 2'd1 | (2'd3 << 2));   // ch0 D1, ch1 E1  -> pass
                      wr(8'h1C, 8'h50 | 2'd0 | (2'd3 << 2));   // ch0 D0, ch1 E1  -> FAIL (step 2)
                      wr(8'h1C, 8'h50 | 2'd1 | (2'd3 << 2));   // pass
        wr(8'h10, 0); wr(8'h14, 4);
        wr(8'h08, 32'h2); wr(8'h04, 32'h5); st = 1; while (!st[1]) rd(8'h08, st);
        rd(8'h24, fl); rd(8'h28, ff);
        $display("A loopback: fails=%0d first_fail_step=%0d (want 1 @ 2)", fl, ff);
        if (fl != 1 || ff != 2) errors = errors + 1;
        wr(8'h04, 32'h0);

        // ---- B: I2C read of ADS1115 config register from vectors, 4 phases/bit, sample at end of SCL high
        load("sim/vec/p4_s3.hex");
        run(st, fl, ff);
        $display("B I2C read 0x8583 (%0d steps): status=%h fails=%0d -> %s", n, st, fl, st[2] ? "PASS" : "FAIL");
        if (!st[2]) errors = errors + 1;
        // recorded waveform (first 128 steps)
        wr(8'h18, 0);
        for (i = 0; i < 128; i = i + 1) begin rd(8'h20, d); wscl[i] = d[0]; wsda[i] = d[1]; end
        $write("   SCL "); for (i = 0; i < 128; i = i + 1) $write("%s", wscl[i] ? "-" : "_"); $write("\n");
        $write("   SDA "); for (i = 0; i < 128; i = i + 1) $write("%s", wsda[i] ? "-" : "_"); $write("\n");

        // ---- C: wrong expected data -> engine must catch it
        tvd = 0;
        wr(8'h18, 0);
        begin : patch
            integer k; for (k = 0; k < n; k = k + 1) if (vec[k][3:2] == 2'd3 && k > 120) begin
                wr(8'h18, k); wr(8'h1C, {vec[k][7:4], 2'd2, vec[k][1:0]}); disable patch; end
        end
        run(st, fl, ff);
        $display("C corrupted expectation: fails=%0d first_fail_step=%0d -> %s", fl, ff, st[3] ? "caught" : "MISSED");
        if (!st[3]) errors = errors + 1;

        // ---- D: tVD sweep. 16 phases/bit (1 step = 16.9 cycles). Slave bits checked at phase s.
        //      Smallest passing s, for each model tVD, = when the data became valid.
        $display("D tVD sweep: rows = model tVD (cycles), cols = sample phase 0..15 of each bit ('#' pass)");
        for (t = 0; t <= 160; t = t + 40) begin
            tvd = t; first_ok = -1;
            $write("   tVD=%3d  ", t);
            for (s = 0; s < 16; s = s + 1) begin
                case (s)
                    0: load("sim/vec/p16_s0.hex");   1: load("sim/vec/p16_s1.hex");   2: load("sim/vec/p16_s2.hex");
                    3: load("sim/vec/p16_s3.hex");   4: load("sim/vec/p16_s4.hex");   5: load("sim/vec/p16_s5.hex");
                    6: load("sim/vec/p16_s6.hex");   7: load("sim/vec/p16_s7.hex");   8: load("sim/vec/p16_s8.hex");
                    9: load("sim/vec/p16_s9.hex");  10: load("sim/vec/p16_s10.hex"); 11: load("sim/vec/p16_s11.hex");
                   12: load("sim/vec/p16_s12.hex"); 13: load("sim/vec/p16_s13.hex"); 14: load("sim/vec/p16_s14.hex");
                   15: load("sim/vec/p16_s15.hex");
                endcase
                wr(8'h0C, 32'd254_516_581);                 // 1.6 MHz steps = 16 x 100 kHz
                run(st, fl, ff);
                $write("%s", st[2] ? "#" : ".");
                if (st[2] && first_ok < 0) first_ok = s;
            end
            if (first_ok >= 0) $display("   data valid by end of phase %0d = %0d cycles after SCL fell",
                                        first_ok, (first_ok + 1) * 27000000 / 1600000);
            else $display("   never valid while SCL is low (slower than the I2C low time)");
        end
        $display("Result: %0d error(s)", errors);
        $finish;
    end
endmodule
