`timescale 1ns/1ps

module p05_uart_vector_tb;
    localparam CLK_HZ = 27_000_000;
    localparam STEPS_PER_BIT = 4;
    localparam FRAME_STEPS = 10 * STEPS_PER_BIT;
    localparam [7:0] PAYLOAD = 8'hA5;
    localparam BAD_EXPECT_STEP = 18;  // Third step of data bit b3 (low).
    localparam [31:0] STEP_INC =
        ((64'd1 << 32) * 115200 * STEPS_PER_BIT + CLK_HZ / 2) / CLK_HZ;

    reg clk = 0, rst_n = 0;
    always #18.519 clk = ~clk;

    reg psel = 0, penable = 0, pwrite = 0, select_uart = 0;
    reg [7:0] paddr = 0;
    reg [31:0] pwdata = 0;
    wire [31:0] pattern_data, uart_data;
    wire ch0_low;
    wire rx = ~ch0_low;  // Ideal pull-up on a simulated line.
    reg [FRAME_STEPS-1:0] observed;

    pattern_apb engine (
        .pclk(clk), .rst_n(rst_n), .psel(psel && !select_uart),
        .penable(penable), .pwrite(pwrite), .paddr(paddr),
        .pwdata(pwdata), .pstrb(4'hF), .prdata(pattern_data),
        .pready(), .pslverr(), .irq(),
        .ch0_low(ch0_low), .ch0_in(rx), .ch1_low(), .ch1_in(rx),
        .ch2_low(), .ch2_in(1'b1), .ch3_low(), .ch3_in(1'b1)
    );

    uart_apb receiver (
        .pclk(clk), .rst_n(rst_n), .psel(psel && select_uart),
        .penable(penable), .pwrite(pwrite), .paddr(paddr),
        .pwdata(pwdata), .pstrb(4'hF), .prdata(uart_data),
        .pready(), .pslverr(), .irq(), .tx(), .rx(rx)
    );

    // Observe the line at each comparison edge; no capture-memory readback is needed.
    wire sample_now = engine.run && engine.tick && !engine.first;
    always @(posedge clk)
        if (!rst_n) observed <= {FRAME_STEPS{1'bx}};
        else if (sample_now && engine.cur_addr < FRAME_STEPS)
            observed[engine.cur_addr] <= rx;

    task apb(input write_en, input uart, input [7:0] address,
             input [31:0] data, output reg [31:0] result);
        begin
            @(negedge clk);
            select_uart = uart;
            pwrite = write_en;
            paddr = address;
            pwdata = data;
            psel = 1;
            @(negedge clk);
            penable = 1;
            @(posedge clk);
            result = uart ? uart_data : pattern_data;
            @(negedge clk);
            penable = 0;
            psel = 0;
        end
    endtask

    task run_frame(input [7:0] label, input stop, input wrong_expected);
        reg [9:0] frame, captured;
        reg level, expected;
        reg [1:0] drive_code, expect_code;
        reg [31:0] ignored, st, failures, first_fail, channels, rx_status, rx_data;
        integer step;
        begin
            @(negedge clk);
            rst_n = 0;
            repeat (3) @(negedge clk);
            rst_n = 1;
            frame = {stop, PAYLOAD, 1'b0};
            apb(1, 0, 8'h0C, STEP_INC, ignored);
            apb(1, 0, 8'h18, 0, ignored);
            for (step = 0; step < FRAME_STEPS; step = step + 1) begin
                level = frame[step / STEPS_PER_BIT];
                expected = level ^ (wrong_expected && step == BAD_EXPECT_STEP);
                drive_code = level ? 2'b01 : 2'b00;
                expect_code = expected ? 2'b11 : 2'b10;
                apb(1, 0, 8'h1C, {24'b0, 4'h5, expect_code, drive_code}, ignored);
            end
            apb(1, 0, 8'h14, FRAME_STEPS, ignored);
            apb(1, 0, 8'h04, 1, ignored);
            st = 0;
            while (!st[1]) apb(0, 0, 8'h08, 0, st);
            apb(0, 0, 8'h24, 0, failures);
            apb(0, 0, 8'h28, 0, first_fail);
            apb(0, 0, 8'h2C, 0, channels);
            apb(0, 1, 8'h08, 0, rx_status);
            apb(0, 1, 8'h20, 0, rx_data);

            for (step = 0; step < FRAME_STEPS; step = step + 1) begin
                if (observed[step] !== frame[step / STEPS_PER_BIT])
                    $fatal(1, "Unexpected RX level at step %0d", step);
                if (step % STEPS_PER_BIT == 1)
                    captured[step / STEPS_PER_BIT] = observed[step];
            end

            $display("%c: RX waveform start=%b data=%02h stop=%b PAT_STATUS=%02h fails=%0d FIRST_FAIL=%0d mask=%h UART_STATUS=%02h RXDATA=%02h",
                     label, captured[0], captured[8:1], captured[9], st[7:0],
                     failures, first_fail, channels[3:0], rx_status[7:0], rx_data[7:0]);
            if (st !== (wrong_expected ? 32'h0A : 32'h06) ||
                failures !== (wrong_expected ? 32'd1 : 32'd0) ||
                (wrong_expected && (first_fail !== BAD_EXPECT_STEP || channels !== 32'h02)) ||
                rx_status !== (stop ? 32'h20 : 32'hA0) || rx_data !== {24'b0, PAYLOAD})
                $fatal(1, "Unexpected results in case %c", label);
        end
    endtask

    reg [31:0] id;
    initial begin
        $dumpfile("p05_uart_vector.vcd");
        $dumpvars(1, p05_uart_vector_tb);
        $dumpvars(0, engine.cur_addr, engine.cap_we, receiver.rvalid, receiver.frame_err);
        repeat (3) @(negedge clk);
        rst_n = 1;
        apb(0, 0, 8'h00, 0, id);
        $display("A: PATG ID=%08h STEPS_PER_BIT=%0d FRAME_STEPS=%0d", id, STEPS_PER_BIT, FRAME_STEPS);
        if (id !== 32'h50415447) $fatal(1, "Wrong vector-engine ID");
        run_frame("B", 1, 0);
        run_frame("C", 1, 1);
        run_frame("D", 0, 0);
        $display("Result: 0 error(s)");
        $finish;
    end

    initial #1_000_000 $fatal(1, "UART vector simulation timed out");
endmodule
