// 01_sys: system block on one APB2 slot (generic component, see ../README.md).
// Bus self-test (ID, SCRATCH, byte lanes), cycle counter, IRQ collector, debug pins.
// Reset comes from the board reset (rst_n), NOT master_prst, so the unknown prst polarity
// can't hold the block in reset. STATUS[5] shows the live master_prst level instead:
// firmware reads it while running = the INACTIVE level (1 -> prst is active-low).
module sys_apb #(
    parameter [7:0]  INST   = 8'd0,
    parameter [7:0]  SLOT   = 8'd1,
    parameter [31:0] CLK_HZ = 32'd27_000_000,
    parameter        N_IRQ  = 13              // bit n = slot n (0 unused), slots 1..12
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
    output wire        irq,            // -> USER_INT0
    input  wire [N_IRQ-1:0] irq_in,    // irq_in[n] = slot n's request (bit 0 unused)
    input  wire        prst_raw,       // master_prst, for polarity discovery
    output reg  [3:0]  dbg
);
    localparam [31:0] ID   = 32'h5359_5330;          // "SYS0"
    localparam [31:0] INFO = {8'd1, 8'd0, INST, SLOT}; // major.minor.inst.slot
    assign pready = 1'b1;
    assign pslverr = 1'b0;
    wire wr = psel & penable & pwrite;

    reg [31:0] ctrl, scratch, scratch_b, cycle, cycle_latch;
    reg [N_IRQ-1:0] pending, mask;
    reg reset_seen;

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            ctrl <= 0; scratch <= 32'hA5A5_5A5A; scratch_b <= 0; cycle <= 0; cycle_latch <= 0;
            pending <= 0; mask <= 0; reset_seen <= 1'b1; dbg <= 0;
        end else begin
            cycle   <= cycle + 1;
            dbg[0]  <= 1'b0;                                    // 1-cycle trigger pulse
            pending <= pending | irq_in;
            if (wr) case (paddr)
                8'h04: ctrl <= pwdata;
                8'h08: if (pwdata[4]) reset_seen <= 1'b0;       // W1C
                8'h0C: scratch <= pwdata;
                8'h10: begin
                    if (pstrb[0]) scratch_b[7:0]   <= pwdata[7:0];
                    if (pstrb[1]) scratch_b[15:8]  <= pwdata[15:8];
                    if (pstrb[2]) scratch_b[23:16] <= pwdata[23:16];
                    if (pstrb[3]) scratch_b[31:24] <= pwdata[31:24];
                end
                8'h1C: begin cycle_latch <= cycle; dbg[0] <= 1'b1; end
                8'h20: pending <= (pending & ~pwdata[N_IRQ-1:0]) | irq_in;   // W1C
                8'h24: mask <= pwdata[N_IRQ-1:0];
                8'h28: dbg[3:1] <= pwdata[7:5];
                8'h2C: pending <= pending | pwdata[N_IRQ-1:0] | irq_in;      // software test
                default: ;
            endcase
        end
    end

    assign irq = ctrl[8] & |(pending & mask);

    always @* begin
        case (paddr)
            8'h00: prdata = ID;
            8'h04: prdata = ctrl;
            8'h08: prdata = {26'd0, prst_raw, reset_seen, 4'd0};
            8'h0C: prdata = scratch;
            8'h10: prdata = scratch_b;
            8'h14: prdata = cycle;
            8'h18: prdata = cycle_latch;
            8'h20: prdata = pending;
            8'h24: prdata = mask;
            8'h28: prdata = {24'd0, dbg[3:1], 5'd0};
            8'h38: prdata = INFO;
            8'h3C: prdata = CLK_HZ;
            default: prdata = 32'd0;
        endcase
    end
endmodule
