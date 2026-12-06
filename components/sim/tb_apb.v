// APB testbench for SYS, UART loopback and shmoo, and the I2C model.
// Compile with -DUART_ONLY for the SYS/UART worksheet path.
`timescale 1ns/1ps
module tb_apb;
    reg clk = 0, rst_n = 0;
    always #18.518 clk = ~clk;                       // 27 MHz
    reg psel = 0, penable = 0, pwrite = 0;
    reg [7:0] paddr = 0; reg [31:0] pwdata = 0; reg [3:0] pstrb = 4'hF;
    reg [2:0] sel = 0;                               // 1 sys, 2 uart, 3 i2ct
    wire [31:0] rd_sys, rd_uart, rd_i2c;
    wire [31:0] prdata = sel == 1 ? rd_sys : sel == 2 ? rd_uart : rd_i2c;
    wire irq_s, irq_u, tx; wire [3:0] dbg;
    integer errors = 0;

    sys_apb  #(.SLOT(1)) u_sys (.pclk(clk), .rst_n(rst_n), .psel(psel && sel==1), .penable(penable), .pwrite(pwrite),
        .paddr(paddr), .pwdata(pwdata), .pstrb(pstrb), .prdata(rd_sys), .pready(), .pslverr(), .irq(irq_s),
        .irq_in(13'd0), .prst_raw(1'b1), .dbg(dbg));
    uart_apb #(.SLOT(2)) u_uart (.pclk(clk), .rst_n(rst_n), .psel(psel && sel==2), .penable(penable), .pwrite(pwrite),
        .paddr(paddr), .pwdata(pwdata), .pstrb(pstrb), .prdata(rd_uart), .pready(), .pslverr(), .irq(irq_u),
        .tx(tx), .rx(1'b1));
`ifndef UART_ONLY
    wire irq_i, sl, dl;
    i2ct_apb #(.SLOT(3)) u_i2c (.pclk(clk), .rst_n(rst_n), .psel(psel && sel==3), .penable(penable), .pwrite(pwrite),
        .paddr(paddr), .pwdata(pwdata), .pstrb(pstrb), .prdata(rd_i2c), .pready(), .pslverr(), .irq(irq_i),
        .scl_low(sl), .scl_in(1'b1), .sda_low(dl), .sda_in(1'b1));
`else
    assign rd_i2c = 32'b0;
`endif

    task wr(input [2:0] s, input [7:0] a, input [31:0] d); begin
        @(posedge clk); sel <= s; psel <= 1; pwrite <= 1; paddr <= a; pwdata <= d;
        @(posedge clk); penable <= 1;
        @(posedge clk); psel <= 0; penable <= 0; pwrite <= 0; end endtask
    task rd(input [2:0] s, input [7:0] a, output [31:0] d); begin
        @(posedge clk); sel <= s; psel <= 1; pwrite <= 0; paddr <= a;
        @(posedge clk); penable <= 1;
        @(posedge clk); d = prdata; psel <= 0; penable <= 0; end endtask
    task expect(input [2:0] s, input [7:0] a, input [31:0] v, input [8*40-1:0] what); reg [31:0] d; begin
        rd(s, a, d);
        if (d !== v) begin errors = errors + 1; $display("FAIL %0s: got %h want %h", what, d, v); end
        else $display("ok   %0s = %h", what, d); end endtask

    integer g, p, ph; reg [31:0] d;
    initial begin
        repeat (5) @(posedge clk); rst_n = 1;
        // ---- sys ----
        expect(1, 8'h00, 32'h5359_5330, "SYS ID");
        expect(1, 8'h0C, 32'hA5A5_5A5A, "SYS SCRATCH reset");
        expect(1, 8'h38, 32'h0100_0001, "SYS INFO");
        wr(1, 8'h10, 0); pstrb <= 4'b0100; wr(1, 8'h10, 32'h11AB_2233); @(posedge clk); pstrb <= 4'hF;
        expect(1, 8'h10, 32'h00AB_0000, "SYS byte lane 2");
        expect(1, 8'h08, 32'h0000_0030, "SYS STATUS (prst=1, reset_seen)");
        // ---- uart ----
        expect(2, 8'h00, 32'h5541_5254, "UART ID");
        expect(2, 8'h10, 32'd18325193 + 1, "UART INC_TX default");
        wr(2, 8'h24, 1);                              // internal loopback
        $display("UART shmoo: rows = RX ppm, cols = sample phase 0..15 ('#' = 4/4 bytes ok)");
        for (p = -60000; p <= 60000; p = p + 10000) begin
            $write("  %6d ppm  ", p);
            for (ph = 0; ph < 16; ph = ph + 1) begin
                wr(2, 8'h14, $rtoi(293203095.0 * (1.0 + p / 1.0e6)));
                uart_trial_fixed(ph, g);
                $write("%s", g == 4 ? "#" : ".");
                if (p == 0 && ph == 8 && g != 4) errors = errors + 1;
                if ((p == 60000 || p == -60000) && ph == 8 && g == 4) errors = errors + 1;
            end
            $write("\n");
        end
`ifndef UART_ONLY
        // ---- i2c tester with model ----
        expect(3, 8'h00, 32'h4932_4354, "I2CT ID");
        wr(3, 8'h04, 32'h20);                         // MODEL_EN
        wr(3, 8'h04, 32'h21);                         // GO
        d = 0; while (!d[1]) rd(3, 8'h08, d);
        if (!d[2]) begin errors = errors + 1; $display("FAIL I2CT model read: status %h", d); end
        else $display("ok   I2CT model read PASS");
        expect(3, 8'h2C, 32'h0000_8583, "I2CT RDATA");
        wr(3, 8'h08, 32'h2); wr(3, 8'h0C, 32'h149); wr(3, 8'h04, 32'h21);
        d = 0; while (!d[1]) rd(3, 8'h08, d);
        if (d[2] || !d[3]) begin errors = errors + 1; $display("FAIL I2CT wrong address: status %h", d); end
        else $display("ok   I2CT wrong address -> NACK");
`endif
        $display("Result: %0d error(s)", errors);
        $finish;
    end

    task uart_trial_fixed(input integer ph, output integer good); integer i, t; reg [31:0] d; begin
        good = 0;
        wr(2, 8'h18, ph);
        wr(2, 8'h08, 32'hC8);
        rd(2, 8'h20, d);                              // flush
        for (i = 0; i < 4; i = i + 1) begin
            wr(2, 8'h1C, (8'h35 + 8'h4B * i) & 8'hFF);
            t = 0; d = 0;
            while (!d[5] && t < 3000) begin rd(2, 8'h08, d); t = t + 1; end
            rd(2, 8'h20, d);
            if (t < 3000 && d[7:0] == ((8'h35 + 8'h4B * i) & 8'hFF)) good = good + 1;
        end
        rd(2, 8'h08, d); if (d[7]) good = 0;
    end endtask
endmodule
