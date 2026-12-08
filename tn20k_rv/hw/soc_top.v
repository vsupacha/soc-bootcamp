// Tang Nano 20K: PicoRV32 (RV32IM) SoC, 27 MHz, firmware preloaded in block RAM.
// Fundamental components: RAM, LED, button, UART, timer and a small interrupt controller.
//
// Memory map
//   0x0000_0000  RAM, RAM_BYTES (default 32 KB). Code, data and stack. Reset vector 0.
//   0x8000_0000  LED      R/W  bits[5:0], 1 = LED on (pins are active-low, inverted here)
//   0x8000_0004  BTN      R    bit0 = S1 (pin 88) raw level
//   0x8000_0008  UART_DATA     W: send byte (when !TX_BUSY). R: oldest received byte, removes it
//   0x8000_000C  UART_STAT R   bit0 TX_BUSY, bit1 RX_VALID (16-byte receive FIFO not empty)
//   0x8000_0010  INFO     R    0x5256_0002 ("RV", version 2)
//   0x8000_0020  IRQ_PEND R    bit0 TIMER, bit1 UART_RX, bit2 BTN (S1 press), bit3 free for a new source
//                         W    write 1 to clear TIMER / BTN. UART_RX is a level: it clears when the FIFO is empty.
//   0x8000_0024  IRQ_EN   R/W  same bit layout; IRQ to the CPU = |(IRQ_PEND & IRQ_EN)
//   0x8000_0030  TIMER_LOAD R/W  period - 1 in clock cycles
//   0x8000_0034  TIMER_COUNT R   counts down from TIMER_LOAD to 0, sets IRQ_PEND.TIMER at 0
//   0x8000_0038  TIMER_CTRL R/W  bit0 enable (writing 1 also reloads the count)
// The controller drives PicoRV32 IRQ line 3. Lines 1 (illegal instruction / EBREAK) and
// 2 (misaligned access) are PicoRV32-internal. A trap with IRQs masked freezes the core
// and shows 101010 on the LEDs.
module soc_top #(
    parameter integer CLK_HZ    = 27_000_000,
    parameter integer BAUD      = 115_200,
    parameter integer RAM_BYTES = 32768,
    parameter integer DEB_BITS  = 18           // S1 debounce sample period = 2^DEB_BITS cycles (~9.7 ms)
) (
    input  wire       clk,       // 27 MHz, pin 4
    input  wire       btn,       // S1, pin 88
    input  wire       uart_rx,   // pin 70, from the USB bridge
    output wire       uart_tx,   // pin 69, to the USB bridge
    output wire [5:0] leds       // pins 15-20, active-low
);
    // ---------------- reset: hold the core for 255 cycles after configuration
    reg [7:0] por = 0;
    wire resetn = &por;
    always @(posedge clk) if (!resetn) por <= por + 1'b1;

    // ---------------- CPU
    wire        mem_valid, mem_instr;
    reg         mem_ready;
    wire [31:0] mem_addr, mem_wdata;
    wire [3:0]  mem_wstrb;
    reg  [31:0] mem_rdata;
    wire        trap;
    wire        irq_out;

    picorv32 #(
        .ENABLE_COUNTERS (1),
        .BARREL_SHIFTER  (1),
        .ENABLE_MUL      (1),
        .ENABLE_DIV      (1),
        .COMPRESSED_ISA  (0),
        .ENABLE_IRQ      (1),
        .ENABLE_IRQ_QREGS(1),
        .ENABLE_IRQ_TIMER(0),
        .LATCHED_IRQ     (32'hFFFF_FFF7),    // line 3 is level-sensitive: it follows the controller
        .PROGADDR_RESET  (32'h0000_0000),
        .PROGADDR_IRQ    (32'h0000_0010),
        .STACKADDR       (RAM_BYTES)
    ) cpu (
        .clk       (clk),
        .resetn    (resetn),
        .trap      (trap),
        .irq       ({28'h0, irq_out, 3'b000}),
        .eoi       (),
        .mem_valid (mem_valid),
        .mem_instr (mem_instr),
        .mem_ready (mem_ready),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_wstrb (mem_wstrb),
        .mem_rdata (mem_rdata)
    );

    // ---------------- address decode
    localparam integer AW = $clog2(RAM_BYTES / 4);   // word address bits
    wire req     = resetn && mem_valid && !mem_ready;   // resetn: bus is undefined before reset
    wire sel_ram = mem_addr[31] == 1'b0;
    wire sel_io  = mem_addr[31] == 1'b1;
    wire sel_p0  = sel_io && mem_addr[13:12] == 2'd0;  // 0x8000_0xxx; pages 1..3 free for new blocks
    wire [AW-1:0] waddr = mem_addr[AW+1:2];

    // ---------------- RAM: four byte lanes, preloaded from fw_b0..3.hex
    wire [3:0] ram_we = (req && sel_ram) ? mem_wstrb : 4'b0000;
    wire [31:0] ram_q;
    ram_lane #(.AW(AW), .INIT("fw_b0.hex")) lane0 (.clk(clk), .we(ram_we[0]), .a(waddr), .d(mem_wdata[ 7: 0]), .q(ram_q[ 7: 0]));
    ram_lane #(.AW(AW), .INIT("fw_b1.hex")) lane1 (.clk(clk), .we(ram_we[1]), .a(waddr), .d(mem_wdata[15: 8]), .q(ram_q[15: 8]));
    ram_lane #(.AW(AW), .INIT("fw_b2.hex")) lane2 (.clk(clk), .we(ram_we[2]), .a(waddr), .d(mem_wdata[23:16]), .q(ram_q[23:16]));
    ram_lane #(.AW(AW), .INIT("fw_b3.hex")) lane3 (.clk(clk), .we(ram_we[3]), .a(waddr), .d(mem_wdata[31:24]), .q(ram_q[31:24]));

    // ---------------- peripherals
    wire [3:0] rsel = mem_addr[5:2];                 // register select within 0x8000_00xx
    wire       io_wr = req && sel_p0 && mem_wstrb != 4'b0;

    reg  [5:0] led_reg = 0;

    // S1: synchronize, sample every 2^DEB_BITS cycles, a press is a 0->1 change of the sampled level
    reg  [1:0]          btn_sync = 0;
    reg  [DEB_BITS-1:0] deb_cnt  = 0;
    reg                 btn_deb  = 0;
    reg                 btn_press = 0;               // one-cycle pulse
    always @(posedge clk) begin
        btn_sync  <= {btn_sync[0], btn};
        deb_cnt   <= deb_cnt + 1'b1;
        btn_press <= 1'b0;
        if (&deb_cnt) begin
            btn_deb   <= btn_sync[1];
            btn_press <= btn_sync[1] && !btn_deb;
        end
    end

    // timer: counts down, reloads, pulses timer_hit at zero
    reg  [31:0] timer_load = CLK_HZ / 4 - 1;
    reg  [31:0] timer_cnt  = 0;
    reg         timer_en   = 0;
    wire        timer_hit  = timer_en && timer_cnt == 0;
    always @(posedge clk) begin
        if (io_wr && rsel == 4'd14) begin
            timer_en  <= mem_wdata[0];
            timer_cnt <= timer_load;
        end else if (timer_en)
            timer_cnt <= timer_hit ? timer_load : timer_cnt - 1'b1;
        if (io_wr && rsel == 4'd12) timer_load <= mem_wdata;
    end

    wire       tx_busy;
    wire       tx_start = req && sel_p0 && rsel == 4'd2 && mem_wstrb[0];
    wire [7:0] rx_byte;
    wire       rx_valid;
    wire       rx_ack   = req && sel_p0 && rsel == 4'd2 && mem_wstrb == 4'b0;

    // interrupt controller: TIMER and BTN are latched events (write 1 to clear), UART_RX is a level.
    // Bit 3 is free: latch a new block's "done" pulse there (it is already in the W1C mask below).
    reg  [3:0] irq_latch = 0;                        // bit0 TIMER, bit2 BTN (bits 1, 3 unused)
    reg  [3:0] irq_en    = 0;
    wire [3:0] irq_pend  = {irq_latch[3], irq_latch[2], rx_valid, irq_latch[0]};
    always @(posedge clk) begin
        if (!resetn) begin
            irq_latch <= 0;
            irq_en    <= 0;
        end else begin
            if (io_wr && rsel == 4'd8) irq_latch <= irq_latch & ~(mem_wdata[3:0] & 4'b1101);
            if (timer_hit) irq_latch[0] <= 1'b1;
            if (btn_press) irq_latch[2] <= 1'b1;
            if (io_wr && rsel == 4'd9) irq_en <= mem_wdata[3:0];
        end
    end
    assign irq_out = |(irq_pend & irq_en);

    uart #(.DIV(CLK_HZ / BAUD)) u_uart (
        .clk(clk), .tx(uart_tx), .rx(uart_rx),
        .tx_data(mem_wdata[7:0]), .tx_start(tx_start), .tx_busy(tx_busy),
        .rx_data(rx_byte), .rx_valid(rx_valid), .rx_ack(rx_ack)
    );

    reg        rd_src;          // read data source: 0 RAM, 1 registers
    reg [31:0] io_q;
    always @(posedge clk) begin
        mem_ready <= 1'b0;
        if (!resetn) begin
            led_reg <= 0;
        end else if (req) begin
            mem_ready <= 1'b1;
            rd_src    <= sel_io;
            io_q      <= 32'h0;
            if (sel_p0) case (rsel)
                4'd0: begin
                          if (mem_wstrb[0]) led_reg <= mem_wdata[5:0];
                          io_q <= {26'h0, led_reg};
                      end
                4'd1:  io_q <= {31'h0, btn_sync[1]};
                4'd2:  io_q <= {24'h0, rx_byte};
                4'd3:  io_q <= {30'h0, rx_valid, tx_busy};
                4'd4:  io_q <= 32'h5256_0002;
                4'd8:  io_q <= {28'h0, irq_pend};
                4'd9:  io_q <= {28'h0, irq_en};
                4'd12: io_q <= timer_load;
                4'd13: io_q <= timer_cnt;
                4'd14: io_q <= {31'h0, timer_en};
                default: io_q <= 32'h0;
            endcase
        end
    end
    always @* mem_rdata = rd_src ? io_q : ram_q;

    assign leds = trap ? ~6'b101010 : ~led_reg;
endmodule

// One byte lane of RAM, inferred as block RAM, read-before-write.
module ram_lane #(
    parameter integer AW   = 12,
    parameter         INIT = ""
) (
    input  wire          clk,
    input  wire          we,
    input  wire [AW-1:0] a,
    input  wire [7:0]    d,
    output reg  [7:0]    q
);
    reg [7:0] mem [0:(1<<AW)-1];
    initial if (INIT != "") $readmemh(INIT, mem);
    always @(posedge clk) begin
        if (we) mem[a] <= d;
        q <= mem[a];
    end
endmodule

// 8N1 UART, fixed divider. RX samples mid-bit after a 2-flop synchronizer, into a 16-byte FIFO.
module uart #(
    parameter integer DIV = 234
) (
    input  wire       clk,
    output reg        tx = 1'b1,
    input  wire       rx,
    input  wire [7:0] tx_data,
    input  wire       tx_start,
    output wire       tx_busy,
    output wire [7:0] rx_data,
    output wire       rx_valid,
    input  wire       rx_ack
);
    // transmitter
    reg [9:0]  tx_sh  = 10'h3FF;
    reg [3:0]  tx_n   = 0;
    reg [15:0] tx_cnt = 0;
    assign tx_busy = tx_n != 0;
    always @(posedge clk) begin
        if (!tx_busy) begin
            if (tx_start) begin
                tx_sh  <= {1'b1, tx_data, 1'b0};
                tx_n   <= 4'd10;
                tx_cnt <= 0;
            end
        end else if (tx_cnt == DIV - 1) begin
            tx_cnt <= 0;
            tx_sh  <= {1'b1, tx_sh[9:1]};
            tx_n   <= tx_n - 1'b1;
        end else
            tx_cnt <= tx_cnt + 1'b1;
        tx <= tx_busy ? tx_sh[0] : 1'b1;
    end

    // receiver state
    reg [2:0]  rx_s   = 3'b111;
    reg [3:0]  rx_n   = 0;      // 0 = idle, 1..9 = start + data bits, 10 = stop
    reg [15:0] rx_cnt = 0;
    reg [7:0]  rx_sh  = 0;
    reg        rx_done_r = 0;

    // receive FIFO (16 bytes): rx_valid = not empty, rx_data = oldest byte, rx_ack pops it
    reg [7:0] fifo [0:15];
    reg [3:0] wp = 0, rp = 0;
    reg [4:0] level = 0;
    wire      rx_done;                 // one-cycle pulse with a good byte in rx_sh
    assign rx_valid = level != 0;
    assign rx_data  = fifo[rp];
    wire push = rx_done && level != 16;     // a byte is lost only if 16 are already waiting
    wire pop  = rx_ack && rx_valid;
    always @(posedge clk) begin
        if (push) begin fifo[wp] <= rx_sh; wp <= wp + 1'b1; end
        if (pop)  rp <= rp + 1'b1;
        level <= level + push - pop;
    end

    // receiver
    assign rx_done = rx_done_r;
    always @(posedge clk) begin
        rx_s <= {rx_s[1:0], rx};
        rx_done_r <= 1'b0;
        if (rx_n == 0) begin
            if (rx_s[2:1] == 2'b10) begin          // falling edge = start bit
                rx_n   <= 4'd1;
                rx_cnt <= DIV / 2;
            end
        end else if (rx_cnt == DIV - 1) begin
            rx_cnt <= 0;
            if (rx_n == 4'd1 && rx_s[2]) rx_n <= 0;   // start bit glitch
            else if (rx_n == 4'd10) begin
                rx_n <= 0;
                rx_done_r <= rx_s[2];              // stop bit must be high
            end else begin
                if (rx_n != 4'd1) rx_sh <= {rx_s[2], rx_sh[7:1]};
                rx_n <= rx_n + 1'b1;
            end
        end else
            rx_cnt <= rx_cnt + 1'b1;
    end
endmodule
