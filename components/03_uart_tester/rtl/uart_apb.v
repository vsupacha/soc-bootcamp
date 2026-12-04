// 03_uart: generic UART on one APB2 slot, usable as a normal MCU UART AND as a test target.
// Tunable "clock uncertainty" knobs: separate TX and RX baud NCOs (INC_TX, INC_RX = 16x baud),
// RX sample phase (which of the 16 sub-bit ticks samples), internal loopback.
// This first version is 8N1 only (FRAME reads back but is not used yet).
// Tester extension (PATTERN/COUNT/INJECT/error counters at 0x40+) is planned for TESTER=1.
module uart_apb #(
    parameter [7:0]  INST   = 8'd0,
    parameter [7:0]  SLOT   = 8'd2,
    parameter [31:0] CLK_HZ = 32'd27_000_000,
    parameter [31:0] BAUD   = 32'd115_200
) (
    input  wire        pclk,
    input  wire        rst_n,
    input  wire        psel, penable, pwrite,
    input  wire [7:0]  paddr,
    input  wire [31:0] pwdata,
    input  wire [3:0]  pstrb,
    output reg  [31:0] prdata,
    output wire        pready,
    output wire        pslverr,
    output wire        irq,
    output wire        tx,
    input  wire        rx
);
    localparam [31:0] ID   = 32'h5541_5254;              // "UART"
    localparam [31:0] INFO = {8'd1, 8'd0, INST, SLOT};
    localparam [63:0] ONE32 = 64'd1 << 32;
    localparam [31:0] INC_TX0 = (ONE32 * BAUD + CLK_HZ / 2) / CLK_HZ;
    localparam [31:0] INC_RX0 = (ONE32 * BAUD * 16 + CLK_HZ / 2) / CLK_HZ;
    assign pready = 1'b1;
    assign pslverr = 1'b0;
    wire wr = psel & penable & pwrite;
    wire rd = psel & penable & ~pwrite;

    reg [31:0] ctrl, frame, inc_tx, inc_rx, rx_cfg, loop;
    reg        err_txovr, rx_ovr, frame_err;

    // ---------------- TX: NCO tick at 1x baud ----------------
    reg [31:0] acc_tx;  reg tick_tx;
    reg [9:0]  tsh;     reg [3:0] tnb;  reg [7:0] tbuf;  reg tpend;
    wire tx_busy = tpend | (tnb != 0);
    assign tx = tsh[0];

    // ---------------- RX: NCO tick at 16x baud ----------------
    reg [31:0] acc_rx;  reg tick_rx;
    reg [2:0]  rxs;                                       // synchronizer
    wire rx_in = loop[0] ? tx : rx;
    wire rx_s  = rxs[2];
    reg        rbusy;   reg [3:0] rsub;  reg [3:0] rbit;  reg [7:0] rsh;
    reg [7:0]  rdata;   reg rvalid;
    wire [3:0] phase = rx_cfg[3:0];

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            ctrl <= 0; frame <= 32'h08; inc_tx <= INC_TX0; inc_rx <= INC_RX0;
            rx_cfg <= 32'd8; loop <= 0; err_txovr <= 0; rx_ovr <= 0; frame_err <= 0;
            acc_tx <= 0; tick_tx <= 0; tsh <= 10'h3FF; tnb <= 0; tbuf <= 0; tpend <= 0;
            acc_rx <= 0; tick_rx <= 0; rxs <= 3'b111;
            rbusy <= 0; rsub <= 0; rbit <= 0; rsh <= 0; rdata <= 0; rvalid <= 0;
        end else begin
            {tick_tx, acc_tx} <= {1'b0, acc_tx} + {1'b0, inc_tx};
            {tick_rx, acc_rx} <= {1'b0, acc_rx} + {1'b0, inc_rx};
            rxs <= {rxs[1:0], rx_in};

            // TX shifter (loads only on a tick, so the start bit is a full bit)
            if (tick_tx) begin
                if (tnb != 0) begin tsh <= {1'b1, tsh[9:1]}; tnb <= tnb - 1'b1; end
                else if (tpend) begin tsh <= {1'b1, tbuf, 1'b0}; tnb <= 4'd10; tpend <= 1'b0; end
            end

            // RX: start detect on a 16x tick, sample at sub-tick == phase
            if (tick_rx) begin
                if (!rbusy) begin
                    if (!rx_s) begin rbusy <= 1'b1; rsub <= 4'd1; rbit <= 4'd0; end
                end else begin
                    rsub <= rsub + 1'b1;
                    if (rsub == phase) begin
                        if (rbit == 0) begin
                            if (rx_s) rbusy <= 1'b0;                  // false start (glitch)
                        end else if (rbit <= 8) begin
                            rsh <= {rx_s, rsh[7:1]};                   // LSB first
                        end else begin                                 // stop bit
                            rbusy <= 1'b0;
                            if (!rx_s) frame_err <= 1'b1;
                            rdata <= rsh;
                            if (rvalid) rx_ovr <= 1'b1;
                            rvalid <= 1'b1;
                        end
                    end
                    if (rsub == 4'd15) rbit <= rbit + 1'b1;
                end
            end

            // APB writes
            if (wr) case (paddr)
                8'h04: ctrl   <= pwdata;
                8'h08: begin
                    if (pwdata[3]) err_txovr <= 1'b0;
                    if (pwdata[6]) rx_ovr    <= 1'b0;
                    if (pwdata[7]) frame_err <= 1'b0;
                end
                8'h0C: frame  <= pwdata;
                8'h10: inc_tx <= pwdata;
                8'h14: inc_rx <= pwdata;
                8'h18: rx_cfg <= pwdata;
                8'h1C: if (tpend) err_txovr <= 1'b1; else begin tbuf <= pwdata[7:0]; tpend <= 1'b1; end
                8'h24: loop   <= pwdata;
                default: ;
            endcase
            if (rd && paddr == 8'h20) rvalid <= 1'b0;                 // read pops
        end
    end

    assign irq = ctrl[8] & ((ctrl[10] & rvalid) | (ctrl[11] & ~tx_busy));

    always @* begin
        case (paddr)
            8'h00: prdata = ID;
            8'h04: prdata = ctrl;
            8'h08: prdata = {24'd0, frame_err, rx_ovr, rvalid, tx_busy, err_txovr, 3'd0};
            8'h0C: prdata = frame;
            8'h10: prdata = inc_tx;
            8'h14: prdata = inc_rx;
            8'h18: prdata = rx_cfg;
            8'h20: prdata = {24'd0, rdata};
            8'h24: prdata = loop;
            8'h38: prdata = INFO;
            8'h3C: prdata = CLK_HZ;
            default: prdata = 32'd0;
        endcase
    end
endmodule
