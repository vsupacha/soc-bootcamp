// Golden ADS1115 model: I2C slave with the ADS1115 register map and adjustable timing.
//   Registers (ptr): 0 conversion (from `conv`), 1 config (reset 0x8583), 2 Lo_thresh (0x8000), 3 Hi_thresh (0x7FFF)
//   Config read-back has bit 15 (OS) = 1, as on the real chip when no conversion is running.
// Adjustable "chip" timing, in clk cycles:
//   tvd     : SDA output valid delay after SCL falls (datasheet tVD;DAT)
//   tsu_min : SDA setup the model needs before SCL rises; violations sample the OLD bit
//             and set the sticky setup_viol flag (datasheet tSU;DAT)
// Runs on the FPGA clock and oversamples SCL/SDA through 2-FF synchronizers (adds a fixed
// latency that the tester's self-calibration measures and subtracts).
module ads1115_model #(parameter [6:0] ADDR = 7'h48) (
    input  wire        clk,
    input  wire        rst,
    input  wire        scl,          // bus levels
    input  wire        sda,
    input  wire [15:0] tvd,
    input  wire [15:0] tsu_min,
    input  wire [15:0] conv,
    output reg         sda_low = 1'b0,
    output reg         setup_viol = 1'b0
);
    reg [2:0] scl_s = 3'b111, sda_s = 3'b111;
    always @(posedge clk) begin
        scl_s <= {scl_s[1:0], scl};
        sda_s <= {sda_s[1:0], sda};
    end
    wire scl_n = scl_s[1], scl_p = scl_s[2];
    wire sda_n = sda_s[1], sda_p = sda_s[2];
    wire scl_rise = scl_n & ~scl_p;
    wire scl_fall = ~scl_n & scl_p;
    wire start_c  = scl_n & scl_p & sda_p & ~sda_n;
    wire stop_c   = scl_n & scl_p & ~sda_p & sda_n;

    // ---- setup-time model ----------------------------------------------------
    reg [15:0] age = 16'hFFFF;      // cycles since the last SDA change
    reg        sda_old = 1'b1;      // SDA value before the last change
    wire changed = sda_n ^ sda_p;
    always @(posedge clk)
        if (changed) begin age <= 16'd1; sda_old <= sda_p; end
        else if (age != 16'hFFFF) age <= age + 16'd1;
    wire young  = (tsu_min != 16'd0) && (changed || age < tsu_min);
    wire bit_in = young ? (changed ? sda_p : sda_old) : sda_n;

    // ---- registers -----------------------------------------------------------
    reg [15:0] cfg = 16'h8583, lo_t = 16'h8000, hi_t = 16'h7FFF;
    reg [1:0]  ptr = 2'd0;
    reg [15:0] rd_val;
    always @* case (ptr)
        2'd0: rd_val = conv;
        2'd1: rd_val = {1'b1, cfg[14:0]};
        2'd2: rd_val = lo_t;
        default: rd_val = hi_t;
    endcase

    // ---- protocol FSM --------------------------------------------------------
    localparam M_IDLE = 2'd0, M_RX = 2'd1, M_TX = 2'd2;
    localparam R_ADDR = 2'd0, R_PTR = 2'd1, R_WH = 2'd2, R_WL = 2'd3;
    reg [1:0]  mst = M_IDLE, rk = R_ADDR;
    reg [3:0]  bc = 4'd0;           // SCL rises seen in this byte (0..9)
    reg [7:0]  sh = 8'd0, wh = 8'd0;
    reg        rw = 1'b0, mack = 1'b1, txb = 1'b0;
    reg [15:0] txw = 16'd0;
    wire [7:0] txbyte = txb ? txw[7:0] : txw[15:8];

    // delayed output: SDA takes value `oval` tvd cycles after an SCL fall
    reg        pend = 1'b0, oval = 1'b1;
    reg [15:0] dc = 16'd0;
    task sched(input v);
        begin
            if (tvd == 16'd0) begin sda_low <= ~v; pend <= 1'b0; end
            else begin oval <= v; dc <= tvd; pend <= 1'b1; end
        end
    endtask

    always @(posedge clk) begin
        if (pend) begin
            if (dc <= 16'd1) begin sda_low <= ~oval; pend <= 1'b0; end
            else dc <= dc - 16'd1;
        end
        if (rst) begin
            mst <= M_IDLE; rk <= R_ADDR; bc <= 4'd0; sh <= 8'd0; sda_low <= 1'b0; pend <= 1'b0;
            cfg <= 16'h8583; lo_t <= 16'h8000; hi_t <= 16'h7FFF; ptr <= 2'd0; setup_viol <= 1'b0;
        end else if (start_c) begin
            mst <= M_RX; rk <= R_ADDR; bc <= 4'd0; sh <= 8'd0; sda_low <= 1'b0; pend <= 1'b0;
        end else if (stop_c) begin
            mst <= M_IDLE; sda_low <= 1'b0; pend <= 1'b0;
        end else if (mst != M_IDLE) begin
            if (scl_rise) begin
                if (bc < 4'd8) begin
                    if (mst == M_RX) begin
                        sh <= {sh[6:0], bit_in};
                        if (young) setup_viol <= 1'b1;
                    end
                    bc <= bc + 4'd1;
                end else if (bc == 4'd8) begin
                    if (mst == M_TX) mack <= sda_n;      // master ACK (0) / NACK (1)
                    bc <= 4'd9;
                end
            end
            if (scl_fall) begin
                if (mst == M_RX) begin
                    if (bc == 4'd8) begin                // byte complete -> ACK slot
                        case (rk)
                            R_ADDR: if (sh[7:1] == ADDR) begin rw <= sh[0]; sched(1'b0); end
                                    else mst <= M_IDLE;  // not our address: stay off the bus
                            R_PTR:  begin ptr <= sh[1:0]; sched(1'b0); end
                            R_WH:   begin wh <= sh; sched(1'b0); end
                            R_WL:   begin
                                        case (ptr)
                                            2'd1: cfg  <= {wh, sh};
                                            2'd2: lo_t <= {wh, sh};
                                            2'd3: hi_t <= {wh, sh};
                                            default: ;       // conversion register is read-only
                                        endcase
                                        sched(1'b0);
                                    end
                        endcase
                    end else if (bc == 4'd9) begin       // ACK slot over
                        bc <= 4'd0;
                        case (rk)
                            R_ADDR: if (rw) begin
                                        mst <= M_TX; txw <= rd_val; txb <= 1'b0; sched(rd_val[15]);
                                    end else begin rk <= R_PTR; sched(1'b1); end
                            R_PTR:  begin rk <= R_WH; sched(1'b1); end
                            R_WH:   begin rk <= R_WL; sched(1'b1); end
                            default: begin rk <= R_WH; sched(1'b1); end
                        endcase
                    end
                end else begin                           // M_TX: send bits MSB first
                    if (bc < 4'd8) sched(txbyte[3'd7 - bc[2:0]]);
                    else if (bc == 4'd8) sched(1'b1);    // release for the master's ACK
                    else begin                           // bc == 9: master ACK slot over
                        if (!mack) begin
                            txb <= ~txb; bc <= 4'd0;
                            sched(txb ? txw[15] : txw[7]);
                        end else begin mst <= M_IDLE; sched(1'b1); end
                    end
                end
            end
        end
    end
endmodule
