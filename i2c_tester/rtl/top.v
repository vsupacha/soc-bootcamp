// Tang Nano 4K: I2C tester vs golden ADS1115 model, both inside the FPGA (internal open-drain bus).
// Sweep: rows = model tVD (0, 8, ... 56 cycles), columns = tester sample point t_smp (0..95 cycles).
// Each point reads the config register (expects 0x8583). Output over UART, pin 8, 115200 8N1:
//     tvd=00 .....###########...   ('#' pass, '.' fail)  -> the pass edge moves right by tvd
// LED: slow blink = every row fails at column 0 and passes at column 95 (sweep is sane),
//      fast blink = something is wrong (or the first sweep has not finished yet).
module top (
    input  wire clk,      // 27 MHz, pin 45
    output wire led,      // pin 10
    output wire tx        // pin 8
);
    localparam NCOL = 96, NROW = 8;

    // power-on reset
    reg [7:0] por = 8'd0;
    wire rst = ~por[7];
    always @(posedge clk) if (!por[7]) por <= por + 8'd1;

    // ---- internal open-drain I2C bus ---------------------------------------
    wire t_scl_low, t_sda_low, m_sda_low;
    wire scl = ~t_scl_low;
    wire sda = ~(t_sda_low | m_sda_low);

    reg        go = 1'b0;
    reg [6:0]  col = 7'd0;
    reg [3:0]  row = 4'd0;
    wire [15:0] tvd = {9'd0, row[2:0], 3'd0};   // row * 8
    wire busy, done, pass, nack;
    wire [15:0] rdata, stretch;
    wire viol;

    i2c_tester u_tester (
        .clk(clk), .rst(rst), .go(go), .mode(1'b0), .addr(7'h48), .ptr(2'd1),
        .wdata(16'h0000), .expected(16'h8583),
        .t_low(16'd135), .t_high(16'd135), .t_su(16'd40), .t_smp({9'd0, col}), .t_buf(16'd135),
        .scl_in(scl), .sda_in(sda), .scl_low(t_scl_low), .sda_low(t_sda_low),
        .busy(busy), .done(done), .pass(pass), .nack(nack), .rdata(rdata), .stretch_cycles(stretch));

    ads1115_model #(.ADDR(7'h48)) u_chip (
        .clk(clk), .rst(rst), .scl(scl), .sda(sda), .tvd(tvd), .tsu_min(16'd0),
        .conv(16'h1234), .sda_low(m_sda_low), .setup_viol(viol));

    // ---- UART ---------------------------------------------------------------
    reg        u_start = 1'b0;
    reg  [7:0] u_data = 8'd0;
    wire       u_busy;
    uart_tx u_tx (.clk(clk), .start(u_start), .data(u_data), .busy(u_busy), .tx(tx));

    function [7:0] hex(input [3:0] n);
        hex = (n < 4'd10) ? (8'h30 + n) : (8'h37 + n);
    endfunction

    // ---- sweep controller ----------------------------------------------------
    localparam C_RUN = 3'd0, C_WAIT = 3'd1, C_PRINT = 3'd2, C_PW1 = 3'd3, C_PW0 = 3'd4, C_PAUSE = 3'd5;
    reg [2:0]       cs = C_RUN;
    reg [NCOL-1:0]  res = {NCOL{1'b0}};
    reg [7:0]       ci = 8'd0;              // character index within a line
    reg [24:0]      pause = 25'd0;
    reg             all_ok = 1'b1, good = 1'b0;

    wire [7:0] tvd8 = tvd[7:0];
    reg  [7:0] ch;
    always @* begin
        if      (ci == 8'd0) ch = "t";
        else if (ci == 8'd1) ch = "v";
        else if (ci == 8'd2) ch = "d";
        else if (ci == 8'd3) ch = "=";
        else if (ci == 8'd4) ch = hex(tvd8[7:4]);
        else if (ci == 8'd5) ch = hex(tvd8[3:0]);
        else if (ci == 8'd6) ch = " ";
        else if (ci < 8'd7 + NCOL) ch = res[ci - 8'd7] ? "#" : ".";
        else if (ci == 8'd7 + NCOL) ch = 8'h0D;
        else ch = 8'h0A;
    end
    wire line_end = (ci == 8'd8 + NCOL);

    always @(posedge clk) begin
        go <= 1'b0; u_start <= 1'b0;
        if (rst) begin
            cs <= C_RUN; col <= 7'd0; row <= 4'd0; all_ok <= 1'b1;
        end else case (cs)
            C_RUN:  begin go <= 1'b1; cs <= C_WAIT; end
            C_WAIT: if (done) begin
                        res[col] <= pass;
                        if (col == NCOL - 1) begin col <= 7'd0; ci <= 8'd0; cs <= C_PRINT; end
                        else begin col <= col + 7'd1; cs <= C_RUN; end
                    end
            C_PRINT: begin
                        if (ci == 8'd0 && (res[0] || !res[NCOL-1])) all_ok <= 1'b0;
                        u_data <= ch; u_start <= 1'b1; cs <= C_PW1;
                     end
            C_PW1:  if (u_busy) cs <= C_PW0;
            C_PW0:  if (!u_busy) begin
                        if (!line_end) begin ci <= ci + 8'd1; cs <= C_PRINT; end
                        else if (row == NROW - 1) begin
                            row <= 4'd0; good <= all_ok; all_ok <= 1'b1; pause <= 25'd0; cs <= C_PAUSE;
                        end else begin row <= row + 4'd1; cs <= C_RUN; end
                    end
            C_PAUSE: if (pause == 25'h1FFFFFF) cs <= C_RUN; else pause <= pause + 25'd1;  // ~1.2 s
            default: cs <= C_RUN;
        endcase
    end

    // ---- LED -------------------------------------------------------------------
    reg [24:0] blink = 25'd0;
    always @(posedge clk) blink <= blink + 25'd1;
    assign led = good ? blink[24] : blink[21];
endmodule
