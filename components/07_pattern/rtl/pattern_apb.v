// 07_pattern: vector (bit-pattern) engine on one APB2 slot - ATE-style stimulus + capture.
// Each memory word is ONE TIME STEP; 2 bits per channel say what happens on that channel:
//   0 = D0 : drive low
//   1 = D1 : release (pull-up -> high), not compared  (also "don't care")
//   2 = E0 : release, expect 0 at the end of the step
//   3 = E1 : release, expect 1 at the end of the step
// Every step the pins are also RECORDED into the capture memory (logic-analyzer mode).
// Step rate = NCO: f_step = INC * CLK_HZ / 2^32 ("the rate is a register"). Steps must be >= 2 clocks.
// Channels are open-drain (chN_low = 1 pulls the pin low), which suits I2C directly.
// Memories are written/read through MEM_ADDR + data ports (auto-increment), since a slot has 256 bytes.
module pattern_apb #(
    parameter [7:0]  INST   = 8'd0,
    parameter [7:0]  SLOT   = 8'd2,
    parameter [31:0] CLK_HZ = 32'd27_000_000,
    parameter        AW     = 10                   // DEPTH = 2^AW steps (1024)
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
    output wire ch0_low, input wire ch0_in,
    output wire ch1_low, input wire ch1_in,
    output wire ch2_low, input wire ch2_in,
    output wire ch3_low, input wire ch3_in
);
    localparam [31:0] ID    = 32'h5041_5447;          // "PATG"
    localparam [31:0] INFO  = {8'd1, 8'd0, INST, SLOT};
    localparam        DEPTH = 1 << AW;
    assign pready = 1'b1;
    assign pslverr = 1'b0;
    wire wr = psel & penable & pwrite;
    wire rd = psel & penable & ~pwrite;

    // ---------------- registers ----------------
    reg [31:0]   ctrl, inc;
    reg [AW-1:0] start, maddr;
    reg [AW:0]   len;
    reg [3:0]    idle_low;
    reg          done_st;
    reg [15:0]   fail_count;
    reg [AW-1:0] first_fail;
    reg [3:0]    first_fail_ch;
    reg          any_fail;

    // ---------------- memories (simple dual-port each -> BSRAM/SSRAM) ----------------
    reg [7:0] stim [0:DEPTH-1];      // written by APB, read by the engine
    reg [3:0] cap  [0:DEPTH-1];      // written by the engine, read by APB
    reg [7:0] stim_q;
    reg [3:0] cap_q;
    reg [AW-1:0] nxt_addr, cur_addr;
    reg        cap_we;
    reg [3:0]  cap_wd;
    always @(posedge pclk) begin
        if (wr && paddr == 8'h1C) stim[maddr] <= pwdata[7:0];
        stim_q <= stim[nxt_addr];
        if (cap_we) cap[cur_addr] <= cap_wd;
        cap_q <= cap[maddr];
    end

    // ---------------- engine ----------------
    reg [31:0] acc;  reg tick;
    reg        run, first;
    reg [AW:0] remaining;
    reg [7:0]  cur;                                 // codes of the current step
    reg [2:0]  s0, s1, s2, s3;                      // input synchronizers
    wire [3:0] lowv;
    wire [3:0] pin_in = ctrl[2] ? {~lowv[2], ~lowv[3], ~lowv[0], ~lowv[1]}   // LOOP: ch0<->ch1, ch2<->ch3
                                : {ch3_in, ch2_in, ch1_in, ch0_in};
    wire [3:0] in_s = {s3[1], s2[1], s1[1], s0[1]};

    genvar c;
    generate for (c = 0; c < 4; c = c + 1) begin : g_ch
        assign lowv[c] = run ? (cur[2*c+1 -: 2] == 2'b00) : idle_low[c];
    end endgenerate
    assign {ch3_low, ch2_low, ch1_low, ch0_low} = lowv;

    // compare: expect codes (bit1 = 1) with expected value bit0
    wire [3:0] exp_en  = {cur[7], cur[5], cur[3], cur[1]};
    wire [3:0] exp_val = {cur[6], cur[4], cur[2], cur[0]};
    wire [3:0] mism    = exp_en & (in_s ^ exp_val);

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            ctrl <= 0; inc <= 32'd63_629_145;          // 400 kHz steps (4 steps per 100 kHz I2C bit)
            start <= 0; len <= 0; maddr <= 0; idle_low <= 0; done_st <= 0;
            fail_count <= 0; first_fail <= 0; first_fail_ch <= 0; any_fail <= 0;
            acc <= 0; tick <= 0; run <= 0; first <= 0; remaining <= 0; cur <= 8'h55;
            nxt_addr <= 0; cur_addr <= 0; cap_we <= 0; cap_wd <= 0;
            s0 <= 3'b111; s1 <= 3'b111; s2 <= 3'b111; s3 <= 3'b111;
        end else begin
            s0 <= {s0[1:0], pin_in[0]}; s1 <= {s1[1:0], pin_in[1]};
            s2 <= {s2[1:0], pin_in[2]}; s3 <= {s3[1:0], pin_in[3]};
            cap_we <= 1'b0;
            if (run) {tick, acc} <= {1'b0, acc} + {1'b0, inc};
            else     begin tick <= 1'b0; acc <= 0; end

            if (run && tick) begin
                if (!first) begin                       // end of a step: record + compare
                    cap_we <= 1'b1; cap_wd <= in_s;
                    if (|mism) begin
                        if (!any_fail) begin first_fail <= cur_addr; first_fail_ch <= mism; end
                        any_fail <= 1'b1;
                        if (fail_count != 16'hFFFF) fail_count <= fail_count + 1'b1;
                    end
                end
                if (remaining == 0 || (ctrl[9] && (any_fail || |mism) && !first)) begin
                    run <= 1'b0; done_st <= 1'b1; cur <= 8'h55;
                end else begin                          // start the next step
                    cur <= stim_q; cur_addr <= nxt_addr; nxt_addr <= nxt_addr + 1'b1;
                    remaining <= remaining - 1'b1; first <= 1'b0;
                end
            end

            if (wr) case (paddr)
                8'h04: begin
                    ctrl <= {pwdata[31:2], 2'b00};
                    if (pwdata[0] && !run && len != 0) begin        // GO
                        run <= 1'b1; first <= 1'b1; remaining <= len; nxt_addr <= start;
                        cur <= 8'h55; fail_count <= 0; any_fail <= 0; first_fail <= 0; first_fail_ch <= 0;
                    end
                    if (pwdata[1]) begin run <= 1'b0; cur <= 8'h55; end   // ABORT
                end
                8'h08: if (pwdata[1]) done_st <= 1'b0;
                8'h0C: inc   <= pwdata;
                8'h10: start <= pwdata[AW-1:0];
                8'h14: len   <= pwdata[AW:0];
                8'h18: maddr <= pwdata[AW-1:0];
                8'h1C: maddr <= maddr + 1'b1;                       // STIM_DATA write, auto-increment
                8'h30: idle_low <= pwdata[3:0];
                default: ;
            endcase
            if (rd && paddr == 8'h20) maddr <= maddr + 1'b1;        // CAP_DATA read, auto-increment
        end
    end

    assign irq = ctrl[8] & done_st;

    always @* begin
        case (paddr)
            8'h00: prdata = ID;
            8'h04: prdata = ctrl;
            8'h08: prdata = {28'd0, any_fail, ~any_fail & done_st, done_st, run};
            8'h0C: prdata = inc;
            8'h10: prdata = start;
            8'h14: prdata = len;
            8'h18: prdata = maddr;
            8'h20: prdata = {28'd0, cap_q};
            8'h24: prdata = fail_count;
            8'h28: prdata = first_fail;
            8'h2C: prdata = first_fail_ch;
            8'h30: prdata = idle_low;
            8'h38: prdata = INFO;
            8'h3C: prdata = CLK_HZ;
            8'h40: prdata = DEPTH;
            8'h44: prdata = {28'd0, in_s};                          // live pin levels
            default: prdata = 32'd0;
        endcase
    end
endmodule
