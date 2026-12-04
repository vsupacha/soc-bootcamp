// 04_i2c_tester: APB2 wrapper around i2c_tester (+ optional ADS1115 golden model).
// Register map: ../README.md. Open-drain pins: *_low = 1 pulls the pin low.
// With CTRL.MODEL_EN = 1 the tester talks to the internal model and releases the pins.
module i2ct_apb #(
    parameter [7:0]  INST   = 8'd0,
    parameter [7:0]  SLOT   = 8'd4,
    parameter [31:0] CLK_HZ = 32'd27_000_000,
    parameter        MODEL  = 1               // 1 = include the golden ADS1115 model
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
    output wire        scl_low,  input wire scl_in,
    output wire        sda_low,  input wire sda_in
);
    localparam [31:0] ID   = 32'h4932_4354;               // "I2CT"
    localparam [31:0] INFO = {8'd1, 8'd0, INST, SLOT};
    assign pready = 1'b1;
    assign pslverr = 1'b0;
    wire wr = psel & penable & pwrite;

    reg [31:0] ctrl;
    reg [9:0]  target;
    reg [15:0] wdata, expected, t_low, t_high, t_su, t_smp, t_buf, m_tvd, m_tsu, t_hd_sta, t_su_sto;
    reg        go, done_st, viol_st;
    wire       busy, done, pass, nack, viol;
    wire [15:0] rdata, stretch;
    wire       model_en = ctrl[5] & (MODEL != 0);

    // bus: internal wired-AND when the model is used, pins otherwise
    wire t_scl_low, t_sda_low, m_sda_low;
    wire bus_scl = model_en ? ~t_scl_low               : scl_in;
    wire bus_sda = model_en ? ~(t_sda_low | m_sda_low) : sda_in;
    assign scl_low = model_en ? 1'b0 : t_scl_low;
    assign sda_low = model_en ? 1'b0 : t_sda_low;

    i2c_tester u_core (
        .clk(pclk), .rst(~rst_n), .go(go), .mode(ctrl[4]), .addr(target[6:0]), .ptr(target[9:8]),
        .wdata(wdata), .expected(expected), .t_low(t_low), .t_high(t_high), .t_su(t_su),
        .t_smp(t_smp), .t_buf(t_buf), .scl_in(bus_scl), .sda_in(bus_sda),
        .scl_low(t_scl_low), .sda_low(t_sda_low), .busy(busy), .done(done), .pass(pass),
        .nack(nack), .rdata(rdata), .stretch_cycles(stretch));

    generate if (MODEL != 0) begin : g_model
        ads1115_model #(.ADDR(7'h48)) u_model (
            .clk(pclk), .rst(~rst_n), .scl(bus_scl), .sda(bus_sda), .tvd(m_tvd), .tsu_min(m_tsu),
            .conv(16'h1234), .sda_low(m_sda_low), .setup_viol(viol));
    end else begin : g_nomodel
        assign m_sda_low = 1'b0;
        assign viol = 1'b0;
    end endgenerate

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            ctrl <= 0; target <= 10'h148; wdata <= 0; expected <= 16'h8583;
            t_low <= 16'd135; t_high <= 16'd135; t_su <= 16'd40; t_smp <= 16'd100; t_buf <= 16'd135;
            m_tvd <= 0; m_tsu <= 0; t_hd_sta <= 16'd120; t_su_sto <= 16'd120;
            go <= 0; done_st <= 0; viol_st <= 0;
        end else begin
            go <= 1'b0;
            if (done) done_st <= 1'b1;
            if (viol) viol_st <= 1'b1;
            if (wr) case (paddr)
                8'h04: begin ctrl <= {pwdata[31:2], 2'b00}; go <= pwdata[0] & ~busy; end   // GO self-clears
                8'h08: begin if (pwdata[1]) done_st <= 1'b0; if (pwdata[4]) viol_st <= 1'b0; end
                8'h0C: target   <= pwdata[9:0];
                8'h10: wdata    <= pwdata[15:0];
                8'h14: expected <= pwdata[15:0];
                8'h18: t_low    <= pwdata[15:0];
                8'h1C: t_high   <= pwdata[15:0];
                8'h20: t_su     <= pwdata[15:0];
                8'h24: t_smp    <= pwdata[15:0];
                8'h28: t_buf    <= pwdata[15:0];
                8'h30: m_tvd    <= pwdata[15:0];
                8'h34: m_tsu    <= pwdata[15:0];
                8'h44: t_hd_sta <= pwdata[15:0];   // stored only: core uses t_low/t_high for now
                8'h48: t_su_sto <= pwdata[15:0];
                default: ;
            endcase
        end
    end

    assign irq = ctrl[8] & done_st;

    always @* begin
        case (paddr)
            8'h00: prdata = ID;
            8'h04: prdata = ctrl;
            8'h08: prdata = {27'd0, viol_st, nack, pass, done_st, busy | go};
            8'h0C: prdata = {22'd0, target};
            8'h10: prdata = wdata;
            8'h14: prdata = expected;
            8'h18: prdata = t_low;
            8'h1C: prdata = t_high;
            8'h20: prdata = t_su;
            8'h24: prdata = t_smp;
            8'h28: prdata = t_buf;
            8'h2C: prdata = rdata;
            8'h30: prdata = m_tvd;
            8'h34: prdata = m_tsu;
            8'h38: prdata = INFO;
            8'h3C: prdata = CLK_HZ;
            8'h40: prdata = stretch;
            8'h44: prdata = t_hd_sta;
            8'h48: prdata = t_su_sto;
            default: prdata = 32'd0;
        endcase
    end
endmodule
