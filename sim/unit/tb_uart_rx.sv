`timescale 1ns / 1ps

// testbench: tb_uart_rx
// purpose: tests uart_rx with back-to-back bytes, start-bit glitches,
//          framing error recovery, and mid-frame reset.
module tb_uart_rx;

    localparam int BIT_NS  = 8640; // 864 clks * 10 ns
    localparam int TICK_NS = 540;  // 54 clks * 10 ns

    logic       clk = 1'b0;
    logic       rst_n;
    logic       rx_tick;
    logic       tx_tick;
    logic       rx_pin;
    logic       rx_sync;
    logic [7:0] rx_data;
    logic       rx_valid;
    logic       rx_frame_err;

    int err_cnt = 0;
    int valid_cnt = 0;
    int ferr_cnt  = 0;
    logic [7:0] last_byte;

    always #5 clk = ~clk;

    baud_gen u_baud (
        .clk     (clk),
        .rst_n   (rst_n),
        .rx_tick (rx_tick),
        .tx_tick (tx_tick)
    );

    sync_2ff u_sync (
        .clk      (clk),
        .rst_n    (rst_n),
        .async_in (rx_pin),
        .sync_out (rx_sync)
    );

    uart_rx dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .rx_tick      (rx_tick),
        .rx_sync      (rx_sync),
        .rx_data      (rx_data),
        .rx_valid     (rx_valid),
        .rx_frame_err (rx_frame_err)
    );

    always @(posedge clk) begin
        if (rx_valid) begin
            valid_cnt++;
            last_byte <= rx_data;
        end
        if (rx_frame_err) begin
            ferr_cnt++;
        end
    end

    task automatic drive_frame(input logic [7:0] b, input logic stop_bit);
        begin
            rx_pin = 1'b0; // start
            #(BIT_NS);
            for (int i = 0; i < 8; i++) begin
                rx_pin = b[i];
                #(BIT_NS);
            end
            rx_pin = stop_bit;
            #(BIT_NS);
        end
    endtask

    initial begin
        rst_n  = 1'b0;
        rx_pin = 1'b1;

        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        #(BIT_NS);

        // 1. normal & back-to-back bytes
        drive_frame(8'hA5, 1'b1);
        if (valid_cnt != 1 || last_byte !== 8'hA5) begin
            $error("expected 0xA5, got 0x%02h (valid_cnt=%0d)", last_byte, valid_cnt);
            err_cnt++;
        end

        drive_frame(8'h00, 1'b1);
        if (valid_cnt != 2 || last_byte !== 8'h00) begin
            $error("expected 0x00, got 0x%02h", last_byte);
            err_cnt++;
        end

        drive_frame(8'hFF, 1'b1);
        if (valid_cnt != 3 || last_byte !== 8'hFF) begin
            $error("expected 0xFF, got 0x%02h", last_byte);
            err_cnt++;
        end

        // 2. start-bit glitch (< 7 rx ticks) should be rejected
        #(BIT_NS);
        rx_pin = 1'b0;
        #(TICK_NS * 3);
        rx_pin = 1'b1;
        #(BIT_NS);
        if (valid_cnt != 3 || ferr_cnt != 0) begin
            $error("glitch triggered false rx/err: valid=%0d ferr=%0d", valid_cnt, ferr_cnt);
            err_cnt++;
        end

        // verify clean recovery right after glitch
        drive_frame(8'h5A, 1'b1);
        if (valid_cnt != 4 || last_byte !== 8'h5A) begin
            $error("failed to recover after glitch, got 0x%02h", last_byte);
            err_cnt++;
        end

        // 3. bad stop bit + held low line break
        drive_frame(8'h3C, 1'b0);
        #(BIT_NS * 2); // keep line low as break
        rx_pin = 1'b1;
        #(BIT_NS);
        if (valid_cnt != 4 || ferr_cnt != 1) begin
            $error("framing err check failed: valid=%0d (exp 4) ferr=%0d (exp 1)", valid_cnt, ferr_cnt);
            err_cnt++;
        end

        // verify clean recovery after line break clears
        drive_frame(8'hC3, 1'b1);
        if (valid_cnt != 5 || last_byte !== 8'hC3) begin
            $error("failed to recover after framing err, got 0x%02h", last_byte);
            err_cnt++;
        end

        // 4. mid-frame reset
        rx_pin = 1'b0;
        #(BIT_NS * 3);
        rst_n  = 1'b0;
        rx_pin = 1'b1;
        repeat (10) @(posedge clk);
        rst_n  = 1'b1;
        #(BIT_NS);

        drive_frame(8'h7E, 1'b1);
        if (valid_cnt != 6 || last_byte !== 8'h7E) begin
            $error("failed to recover after mid-frame reset, got 0x%02h", last_byte);
            err_cnt++;
        end

        if (err_cnt == 0)
            $display("PASS: tb_uart_rx");
        else
            $fatal(1, "FAIL: tb_uart_rx (%0d errors)", err_cnt);
        $finish;
    end

endmodule