// I2C master "tester": runs one fixed transaction with programmable timing and checks the result.
// All times are in clk cycles (27 MHz -> 37 ns per step). Open-drain: *_low = 1 pulls the line low.
//
// mode 0 : S, addr+W, ptr, Sr, addr+R, read 2 bytes (ACK, NACK), P      -> pass if rdata == expected
// mode 1 : S, addr+W, ptr, wdata[15:8], wdata[7:0], P, then the mode-0 read -> pass if rdata == expected
//
// Timing knobs ("the rate is a register"):
//   t_low / t_high : SCL low / high time (also START/STOP hold and setup)
//   t_su           : SDA changes this many cycles before SCL is released (data setup)
//   t_smp          : read sample point, cycles after SCL is pulled low (must be < t_low)
//   t_buf          : bus-free time after STOP
module i2c_tester (
    input  wire        clk,
    input  wire        rst,
    input  wire        go,           // 1-cycle pulse: start one transaction
    input  wire        mode,
    input  wire [6:0]  addr,
    input  wire [1:0]  ptr,
    input  wire [15:0] wdata,
    input  wire [15:0] expected,
    input  wire [15:0] t_low,
    input  wire [15:0] t_high,
    input  wire [15:0] t_su,
    input  wire [15:0] t_smp,
    input  wire [15:0] t_buf,
    input  wire        scl_in,       // bus levels
    input  wire        sda_in,
    output reg         scl_low,
    output reg         sda_low,
    output reg         busy,
    output reg         done,         // 1-cycle pulse when the result is valid
    output reg         pass,
    output reg         nack,         // a written byte (or the address) was not acknowledged
    output reg  [15:0] rdata,
    output reg  [15:0] stretch_cycles // SCL held low by the slave (includes 2-cycle sync latency per bit)
);
    // ---- symbol program ----------------------------------------------------
    localparam T_START = 3'd0, T_W = 3'd1, T_RA = 3'd2, T_RN = 3'd3,
               T_RS    = 3'd4, T_STOP = 3'd5, T_END = 3'd6;
    reg [3:0] pc;
    reg [3:0] bitn;
    reg [2:0] st;
    reg [7:0] sd;
    always @* begin
        st = T_END; sd = 8'h00;
        if (!mode) begin
            case (pc)
                4'd0: st = T_START;
                4'd1: begin st = T_W; sd = {addr, 1'b0}; end
                4'd2: begin st = T_W; sd = {6'd0, ptr}; end
                4'd3: st = T_RS;
                4'd4: begin st = T_W; sd = {addr, 1'b1}; end
                4'd5: st = T_RA;
                4'd6: st = T_RN;
                4'd7: st = T_STOP;
                default: st = T_END;
            endcase
        end else begin
            case (pc)
                4'd0:  st = T_START;
                4'd1:  begin st = T_W; sd = {addr, 1'b0}; end
                4'd2:  begin st = T_W; sd = {6'd0, ptr}; end
                4'd3:  begin st = T_W; sd = wdata[15:8]; end
                4'd4:  begin st = T_W; sd = wdata[7:0]; end
                4'd5:  st = T_STOP;
                4'd6:  st = T_START;
                4'd7:  begin st = T_W; sd = {addr, 1'b0}; end
                4'd8:  begin st = T_W; sd = {6'd0, ptr}; end
                4'd9:  st = T_RS;
                4'd10: begin st = T_W; sd = {addr, 1'b1}; end
                4'd11: st = T_RA;
                4'd12: st = T_RN;
                4'd13: st = T_STOP;
                default: st = T_END;
            endcase
        end
    end

    // ---- current bit slot ----------------------------------------------------
    localparam K_TX = 2'd0, K_RX = 2'd1, K_RS = 2'd2, K_STOP = 2'd3;
    reg [1:0] kind;
    reg       txbit;
    always @* begin
        kind = K_TX; txbit = 1'b1;
        case (st)
            T_W:        if (bitn < 4'd8) begin kind = K_TX; txbit = sd[3'd7 - bitn[2:0]]; end
                        else kind = K_RX;                               // slave ACK
            T_RA, T_RN: if (bitn < 4'd8) kind = K_RX;
                        else begin kind = K_TX; txbit = (st == T_RN); end // master ACK / NACK
            T_RS:       kind = K_RS;
            T_STOP:     kind = K_STOP;
            default:    kind = K_TX;
        endcase
    end
    wire last_slot = (st == T_RS || st == T_STOP) ? 1'b1 : (bitn == 4'd8);

    // SDA change point inside the low phase: t_su cycles before SCL is released
    wire [15:0] t_drv = (t_su + 16'd1 >= t_low) ? 16'd0 : (t_low - 16'd1 - t_su);

    // ---- input synchronizers --------------------------------------------------
    reg [1:0] scl_s = 2'b11, sda_s = 2'b11;
    always @(posedge clk) begin
        scl_s <= {scl_s[0], scl_in};
        sda_s <= {sda_s[0], sda_in};
    end
    wire scl_i = scl_s[1];
    wire sda_i = sda_s[1];

    // ---- engine -------------------------------------------------------------
    localparam S_IDLE = 3'd0, S_GO = 3'd1, S_START = 3'd2, S_LOW = 3'd3,
               S_HIGH = 3'd4, S_RSH = 3'd5, S_BUF = 3'd6, S_DONE = 3'd7;
    reg [2:0]  state;
    reg [15:0] cnt;
    reg        rbit, err_nack;
    reg [7:0]  rsh;

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            state <= S_IDLE; scl_low <= 1'b0; sda_low <= 1'b0; busy <= 1'b0;
            pass <= 1'b0; nack <= 1'b0; rdata <= 16'd0; stretch_cycles <= 16'd0;
            pc <= 4'd0; bitn <= 4'd0; cnt <= 16'd0; rbit <= 1'b1; err_nack <= 1'b0; rsh <= 8'd0;
        end else case (state)
            S_IDLE: begin
                scl_low <= 1'b0; sda_low <= 1'b0;
                if (go) begin
                    busy <= 1'b1; pc <= 4'd0; bitn <= 4'd0; err_nack <= 1'b0;
                    stretch_cycles <= 16'd0; rdata <= 16'd0; state <= S_GO;
                end
            end
            S_GO: begin                                  // begin a START or finish
                if (st == T_START) begin sda_low <= 1'b1; cnt <= 16'd0; state <= S_START; end
                else state <= S_DONE;
            end
            S_START: begin                               // tHD;STA
                if (cnt + 16'd1 >= t_high) begin
                    scl_low <= 1'b1; cnt <= 16'd0; pc <= pc + 4'd1; bitn <= 4'd0; state <= S_LOW;
                end else cnt <= cnt + 16'd1;
            end
            S_LOW: begin
                if (kind == K_RX && cnt == 16'd0) sda_low <= 1'b0;   // hand SDA to the slave
                if (cnt == t_drv) begin
                    case (kind)
                        K_TX:    sda_low <= ~txbit;
                        K_RS:    sda_low <= 1'b0;                      // SDA high before repeated START
                        K_STOP:  sda_low <= 1'b1;                      // SDA low before STOP
                        default: ;
                    endcase
                end
                if (kind == K_RX && cnt == t_smp) rbit <= sda_i;      // tester sample point
                if (cnt + 16'd1 >= t_low) begin scl_low <= 1'b0; cnt <= 16'd0; state <= S_HIGH; end
                else cnt <= cnt + 16'd1;
            end
            S_HIGH: begin
                if (!scl_i && cnt == 16'd0) stretch_cycles <= stretch_cycles + 16'd1; // wait for SCL high
                else if (cnt + 16'd1 >= t_high) begin
                    case (kind)
                        K_RS:   begin sda_low <= 1'b1; cnt <= 16'd0; state <= S_RSH; end  // repeated START
                        K_STOP: begin sda_low <= 1'b0; cnt <= 16'd0; state <= S_BUF; end  // STOP
                        default: begin
                            if (st == T_W && bitn == 4'd8 && rbit) err_nack <= 1'b1;
                            if ((st == T_RA || st == T_RN) && bitn < 4'd8) rsh <= {rsh[6:0], rbit};
                            if (st == T_RA && bitn == 4'd7) rdata[15:8] <= {rsh[6:0], rbit};
                            if (st == T_RN && bitn == 4'd7) rdata[7:0]  <= {rsh[6:0], rbit};
                            scl_low <= 1'b1; cnt <= 16'd0;
                            if (last_slot) begin pc <= pc + 4'd1; bitn <= 4'd0; end
                            else bitn <= bitn + 4'd1;
                            state <= S_LOW;
                        end
                    endcase
                end else cnt <= cnt + 16'd1;
            end
            S_RSH: begin                                 // tHD;STA after repeated START
                if (cnt + 16'd1 >= t_high) begin
                    scl_low <= 1'b1; cnt <= 16'd0; pc <= pc + 4'd1; bitn <= 4'd0; state <= S_LOW;
                end else cnt <= cnt + 16'd1;
            end
            S_BUF: begin                                 // tBUF after STOP
                if (cnt + 16'd1 >= t_buf) begin pc <= pc + 4'd1; bitn <= 4'd0; state <= S_GO; end
                else cnt <= cnt + 16'd1;
            end
            S_DONE: begin
                busy <= 1'b0; done <= 1'b1; nack <= err_nack;
                pass <= !err_nack && (rdata == expected);
                state <= S_IDLE;
            end
            default: state <= S_IDLE;
        endcase
    end
endmodule
