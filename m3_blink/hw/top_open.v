// m3_blink, open-flow top (yosys + nextpnr-himbaechel + Apicula). Same pins and memory map as the
// Gowin flow: GPIO0 bit 0 -> LED (pin 10), UART0 TX -> pin 8, FLASH 32 KB @0x0, SRAM 16 KB @0x20000000.
// Instead of the Gowin_EMPU IP, the design wires the hard EMCU itself: flash AHB client and
// SRAM in BSRAM are adapted from Apicula examples/emcu-with-apb-blinky.v (MIT).
`default_nettype none
module top (
    input  wire clk,       // 27 MHz, pin 45
    input  wire rst_n,     // button, pin 15
    output wire led,       // pin 10
    output wire uart_tx    // pin 8
);
    wire GND = 1'b0, VCC = 1'b1;
    GSR gsr (.GSRI(rst_n));

    wire [15:0] gpio_out, gpio_oe;
    wire        mtx_hreset_n;
    // flash (AHB target)
    wire        f_hsel;  wire [1:0] f_htrans; wire [28:0] f_haddr; wire [31:0] f_rdata; wire f_ready;
    // SRAM
    wire [12:0] s_addr;  wire s_cs; wire [3:0] s_wren; wire [31:0] s_wdata, s_rdata;

    EMCU cpu (
        .FCLK(clk), .PORESETN(GND), .SYSRESETN(GND), .RTCSRCCLK(GND), .MTXHRESETN(mtx_hreset_n),
        .IOEXPOUTPUTO(gpio_out), .IOEXPOUTPUTENO(gpio_oe), .IOEXPINPUTI({15'b0, led}),
        .UART0RXDI(VCC), .UART1RXDI(VCC), .UART0TXDO(uart_tx), .UART1TXDO(),
        .UART0BAUDTICK(), .UART1BAUDTICK(), .INTMONITOR(),
        .SRAM0ADDR(s_addr), .SRAM0CS(s_cs), .SRAM0WREN(s_wren), .SRAM0WDATA(s_wdata), .SRAM0RDATA(s_rdata),
        .TARGFLASH0HSEL(f_hsel), .TARGFLASH0HADDR(f_haddr), .TARGFLASH0HTRANS(f_htrans),
        .TARGFLASH0HSIZE(), .TARGFLASH0HBURST(), .TARGFLASH0HREADYMUX(),
        .TARGFLASH0HRDATA(f_rdata), .TARGFLASH0HRUSER(3'b0), .TARGFLASH0HRESP(GND),
        .TARGFLASH0EXRESP(GND), .TARGFLASH0HREADYOUT(f_ready),
        .TARGEXP0HSEL(), .TARGEXP0HADDR(), .TARGEXP0HTRANS(), .TARGEXP0HWRITE(), .TARGEXP0HSIZE(),
        .TARGEXP0HBURST(), .TARGEXP0HPROT(), .TARGEXP0MEMATTR(), .TARGEXP0EXREQ(), .TARGEXP0HMASTER(),
        .TARGEXP0HWDATA(), .TARGEXP0HMASTLOCK(), .TARGEXP0HREADYMUX(), .TARGEXP0HAUSER(), .TARGEXP0HWUSER(),
        .TARGEXP0HRDATA(32'b0), .TARGEXP0HREADYOUT(GND), .TARGEXP0HRESP(VCC), .TARGEXP0EXRESP(GND),
        .TARGEXP0HRUSER(3'b0),
        .INITEXP0HRDATA(), .INITEXP0HREADY(), .INITEXP0HRESP(), .INITEXP0EXRESP(), .INITEXP0HRUSER(),
        .INITEXP0HSEL(GND), .INITEXP0HADDR(32'b0), .INITEXP0HTRANS(2'b0), .INITEXP0HWRITE(GND),
        .INITEXP0HSIZE(3'b0), .INITEXP0HBURST(3'b0), .INITEXP0HPROT(4'b0), .INITEXP0MEMATTR(2'b0),
        .INITEXP0EXREQ(GND), .INITEXP0HMASTER(4'b0), .INITEXP0HWDATA(32'b0), .INITEXP0HMASTLOCK(GND),
        .INITEXP0HAUSER(GND), .INITEXP0HWUSER(4'b0),
        .APBTARGEXP2PSEL(), .APBTARGEXP2PADDR(), .APBTARGEXP2PSTRB(), .APBTARGEXP2PPROT(),
        .APBTARGEXP2PENABLE(), .APBTARGEXP2PWRITE(), .APBTARGEXP2PWDATA(),
        .APBTARGEXP2PRDATA(32'b0), .APBTARGEXP2PREADY(VCC), .APBTARGEXP2PSLVERR(GND),
        .MTXREMAP(4'b0), .DAPTDO(), .DAPJTAGNSW(), .DAPNTDOEN(), .DAPSWDITMS(GND), .DAPTDI(GND),
        .DAPNTRST(GND), .DAPSWCLKTCK(GND), .TPIUTRACEDATA(), .TPIUTRACECLK(),
        .GPINT(5'b0), .FLASHERR(GND), .FLASHINT(GND)
    );

    assign led = gpio_out[0];   // OE ignored: IOEXPOUTPUTENO polarity is not documented (the Gowin wrapper is encrypted)

    // ---- flash: AHB client for FLASH256K (32 KB, 32-bit words) ----
    localparam F_IDLE = 2'd0, F_READ = 2'd1, F_OKAY = 2'd2;
    reg [1:0]  f_state;
    reg        f_se;
    reg [12:0] f_word;
    always @(posedge clk) begin
        if (!(rst_n & mtx_hreset_n)) begin
            f_state <= F_IDLE; f_se <= 1'b0;
        end else case (f_state)
            F_IDLE: if (f_hsel & f_htrans[1]) begin f_state <= F_READ; f_word <= f_haddr[14:2]; f_se <= 1'b1; end
            F_READ: begin f_se <= 1'b0; f_state <= (f_hsel & f_htrans[1]) ? F_OKAY : F_IDLE; end
            F_OKAY: if (f_hsel & f_htrans[1]) f_state <= F_IDLE;
            default: f_state <= F_IDLE;
        endcase
    end
    assign f_ready = (f_state == F_IDLE);
    FLASH256K rom (.DOUT(f_rdata), .XADR(f_word[12:6]), .YADR(f_word[5:0]), .XE(rst_n), .YE(rst_n),
                   .SE(f_se), .ERASE(GND), .PROG(GND), .NVSTR(GND), .DIN(32'b0));

    // ---- SRAM 16 KB: 4 byte lanes x 2 banks of SDPB 2048x8 (one BSRAM = 2 KB) ----
    reg bank_q;                                   // bank of the last read, for the output mux
    always @(posedge clk) if (s_cs) bank_q <= s_addr[11];
    wire [7:0] rd [0:7];
    genvar b, l;
    generate for (b = 0; b < 2; b = b + 1) begin : g_bank
        for (l = 0; l < 4; l = l + 1) begin : g_lane
            wire [23:0] unused;
            SDPB #(.BIT_WIDTH_0(8), .BIT_WIDTH_1(8), .BLK_SEL_0({1'b0, b[0], 1'b1}), .BLK_SEL_1({1'b0, b[0], 1'b1}),
                   .READ_MODE(1'b0), .RESET_MODE("SYNC")) ram (
                .DO({unused, rd[b*4+l]}), .DI({24'b0, s_wdata[l*8 +: 8]}),
                .BLKSELA({GND, s_addr[11], s_cs}), .BLKSELB({GND, s_addr[11], s_cs}),
                .ADA({s_addr[10:0], 3'b000}), .ADB({s_addr[10:0], 3'b000}),
                .CLKA(clk), .CLKB(clk), .CEA(s_wren[l]), .CEB(!s_wren[l]), .OCE(VCC),
                .RESETA(GND), .RESETB(!rst_n));
        end
    end endgenerate
    assign s_rdata = bank_q ? {rd[7], rd[6], rd[5], rd[4]} : {rd[3], rd[2], rd[1], rd[0]};
endmodule
