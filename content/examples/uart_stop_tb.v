`timescale 1ns/1ps

module uart_stop_tb;
    localparam realtime BIT_NS = 1.0e9 / 115200.0;
    localparam [7:0] PAYLOAD = 8'hA5;

    reg pclk = 0;
    always #18.519 pclk = ~pclk;

    reg rst_n = 0;
    reg rx = 1;
    reg psel = 0, penable = 0;
    reg [7:0] paddr = 0;
    wire [31:0] prdata;

    uart_apb dut (
        .pclk(pclk), .rst_n(rst_n),
        .psel(psel), .penable(penable), .pwrite(1'b0),
        .paddr(paddr), .pwdata(32'b0), .pstrb(4'b1111),
        .prdata(prdata), .pready(), .pslverr(), .irq(), .tx(), .rx(rx)
    );

    wire stop_sample = dut.tick_rx && dut.rbusy &&
                       dut.rsub == dut.phase && dut.rbit == 9;

    task read_register(input [7:0] address, output reg [31:0] value);
        begin
            @(negedge pclk);
            paddr = address;
            psel = 1;
            @(negedge pclk);
            penable = 1;
            @(posedge pclk);
            value = prdata;  // Capture the bus value before RXDATA clears RX_VALID.
            @(negedge pclk);
            penable = 0;
            psel = 0;
        end
    endtask

    task try_frame(input bad_stop);
        integer bit_index;
        reg [31:0] status, data, status_after_read;
        begin
            @(negedge pclk);
            rst_n = 0;
            rx = 1;
            repeat (4) @(negedge pclk);
            rst_n = 1;
            #(BIT_NS);
            $display("FRAME_START stop=%b time_ns=%.3f", !bad_stop, $realtime);
            rx = 0;
            #(BIT_NS);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                rx = PAYLOAD[bit_index];
                #(BIT_NS);
            end
            rx = !bad_stop;
            #(BIT_NS);
            rx = 1;

            read_register(8'h08, status);
            read_register(8'h20, data);
            read_register(8'h08, status_after_read);
            $display("stop=%b STATUS=0x%02h RXDATA=0x%02h STATUS_AFTER_READ=0x%02h",
                     !bad_stop, status[7:0], data[7:0], status_after_read[7:0]);
            if (status !== (bad_stop ? 32'hA0 : 32'h20) ||
                data !== {24'b0, PAYLOAD} ||
                status_after_read !== (bad_stop ? 32'h80 : 32'h00))
                $fatal(1, "Unexpected UART register result");
        end
    endtask

    always @(posedge pclk)
        if (rst_n && stop_sample)
            $display("STOP_SAMPLE value=%b time_ns=%.3f", dut.rx_s, $realtime);

    initial begin
        $dumpfile("uart_stop.vcd");
        $dumpvars(1, uart_stop_tb);
        $dumpvars(0, dut.rx_s, dut.rvalid, dut.frame_err);
        try_frame(0);
        try_frame(1);
        $display("PASS: normal frame and framing error detected");
        $finish;
    end
endmodule
