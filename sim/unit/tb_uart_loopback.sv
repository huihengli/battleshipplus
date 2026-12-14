`timescale 1ns / 1ps

// testbench: tb_uart_loopback
// author:    Kuku Dompreh (5707231)
// purpose:   tests uart_tx -> uart_rx loopback at nominal baud, +/-2% clock drift,
//            and framing error recovery after a line-low break

module tb_uart_loopback;

    // separate tx and rx clocks so we can shift tx freq to test baud drift
    real tx_half_period = 5.0; // starts at 100 MHz
    logic clk_tx = 1'b0;
    logic clk_rx = 1'b0;
    logic rst_n;

    always #(tx_half_period) clk_tx = ~clk_tx;
    always #5.0 clk_rx = ~clk_rx; // fixed 100 MHz rx clock

    // tx side
    logic tx_rx_tick_unused;
    logic tx_tick;
    logic tx_start;
    logic [7:0] tx_data;
    logic tx_busy;
    logic tx_done;
    logic tx_wire;

    // rx side
    logic rx_tick;
    logic rx_tx_tick_unused;
    logic force_low = 1'b0; // pulls rx wire low to trigger a framing error
    logic rx_wire;
    logic rx_sync;
    logic [7:0] rx_data;
    logic rx_valid;
    logic rx_frame_err;

    int err_cnt = 0;
    int ferr_cnt = 0;

    assign rx_wire = force_low ? 1'b0 : tx_wire;

    baud_gen u_baud_tx (
        .clk(clk_tx),
        .rst_n(rst_n),
        .rx_tick(tx_rx_tick_unused),
        .tx_tick(tx_tick)
    );

    uart_tx u_tx (
        .clk(clk_tx),
        .rst_n(rst_n),
        .tx_tick(tx_tick),
        .tx_start(tx_start),
        .tx_data(tx_data),
        .tx_busy(tx_busy),
        .tx_done(tx_done),
        .uart_tx(tx_wire)
    );

    baud_gen u_baud_rx (
        .clk(clk_rx),
        .rst_n(rst_n),
        .rx_tick(rx_tick),
        .tx_tick(rx_tx_tick_unused)
    );

    sync_2ff u_sync (
        .clk(clk_rx),
        .rst_n(rst_n),
        .async_in(rx_wire),
        .sync_out(rx_sync)
    );

    uart_rx u_rx (
        .clk(clk_rx),
        .rst_n(rst_n),
        .rx_tick(rx_tick),
        .rx_sync(rx_sync),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_frame_err(rx_frame_err)
    );

    // count framing errors seen by uart_rx
    always @(posedge clk_rx) begin
        if (rx_frame_err) begin
            ferr_cnt = ferr_cnt + 1;
        end
    end

    // sends one byte on tx and checks rx gets the same byte back
    task send_expect(input logic [7:0] val);
        logic [7:0] got;
        logic got_valid;
        int cnt;
        begin
            got = 8'h00;
            got_valid = 1'b0;

            fork
                // kick tx and wait for it to finish shifting out the stop bit
                begin
                    @(posedge clk_tx);
                    tx_data <= val;
                    tx_start <= 1'b1;
                    @(posedge clk_tx);
                    tx_start <= 1'b0;
                    wait (tx_done == 1'b1);
                end

                // wait for rx_valid with a 150 us timeout (15,000 cycles at 100 MHz)
                begin
                    cnt = 0;
                    while (!got_valid && cnt < 15_000) begin
                        @(posedge clk_rx);
                        if (rx_valid) begin
                            got = rx_data;
                            got_valid = 1'b1;
                        end
                        cnt = cnt + 1;
                    end
                end
            join

            if (!got_valid) begin
                $error("timeout waiting for rx_valid (sent 0x%02h)", val);
                err_cnt = err_cnt + 1;
            end
            else if (got !== val) begin
                $error("loopback mismatch: sent 0x%02h, got 0x%02h", val, got);
                err_cnt = err_cnt + 1;
            end
        end
    endtask

    initial begin
        logic [7:0] vec [0:5];
        int i;
        vec[0] = 8'hA5; vec[1] = 8'h00; vec[2] = 8'hFF;
        vec[3] = 8'h5A; vec[4] = 8'h01; vec[5] = 8'h80;

        rst_n = 1'b0;
        tx_start = 1'b0;
        tx_data = 8'h00;

        repeat (20) @(posedge clk_rx);
        rst_n = 1'b1;
        repeat (20) @(posedge clk_rx);

        // 1. nominal 0% drift
        for (i = 0; i < 6; i = i + 1) begin
            send_expect(vec[i]);
        end

        // 2. +2% tx clock drift (tx faster: 9.8 ns period vs 10.0 ns rx)
        tx_half_period = 4.9;
        #20_000;
        for (i = 0; i < 6; i = i + 1) begin
            send_expect(vec[i]);
        end

        // 3. -2% tx clock drift (tx slower: 10.2 ns period vs 10.0 ns rx)
        tx_half_period = 5.1;
        #20_000;
        for (i = 0; i < 6; i = i + 1) begin
            send_expect(vec[i]);
        end

        // 4. force a framing error by holding the line low, then check clean recovery
        tx_half_period = 5.0;
        #20_000;
        force_low = 1'b1;
        #100_000;
        force_low = 1'b0;
        #20_000;

        if (ferr_cnt == 0) begin
            $error("expected rx_frame_err during forced line-low break");
            err_cnt = err_cnt + 1;
        end
        send_expect(8'h99);

        if (err_cnt == 0) begin
            $display("PASS: tb_uart_loopback");
        end
        else begin
            $fatal(1, "FAIL: tb_uart_loopback (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule