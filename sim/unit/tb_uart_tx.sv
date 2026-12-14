`timescale 1ns / 1ps

// testbench: tb_uart_tx
// author:    Kuku Dompreh (5707231)
// purpose:   checks uart_tx reset state, start-bit width, 8-N-1 framing,
//            and ignoring tx_start while busy

module tb_uart_tx;

    localparam int BIT_CLKS = 864;

    logic clk = 1'b0;
    logic rst_n;
    logic rx_tick;
    logic tx_tick;
    logic tx_start;
    logic [7:0] tx_data;
    logic tx_busy;
    logic tx_done;
    logic uart_tx;

    int err_cnt = 0;

    always #5 clk = ~clk;

    baud_gen u_baud (
        .clk(clk),
        .rst_n(rst_n),
        .rx_tick(rx_tick),
        .tx_tick(tx_tick)
    );

    uart_tx dut (
        .clk(clk),
        .rst_n(rst_n),
        .tx_tick(tx_tick),
        .tx_start(tx_start),
        .tx_data(tx_data),
        .tx_busy(tx_busy),
        .tx_done(tx_done),
        .uart_tx(uart_tx)
    );

    task send_and_check(input logic [7:0] exp_byte, input bit check_start_width);
        logic [7:0] got_byte;
        int start_clks;
        int i;
        begin
            @(posedge clk);
            tx_data <= exp_byte;
            tx_start <= 1'b1;
            @(posedge clk);
            tx_start <= 1'b0;

            // wait for falling edge of start bit
            @(negedge uart_tx);

            if (check_start_width) begin
                // only valid when bit 0 is 1; #1 samples after NBA updates
                start_clks = 0;
                while (uart_tx == 1'b0) begin
                    @(posedge clk);
                    #1;
                    start_clks++;
                end
                if (start_clks != BIT_CLKS) begin
                    $error("start bit width wrong: got %0d clks, exp %0d", start_clks, BIT_CLKS);
                    err_cnt++;
                end
                // move to mid-bit 0 after rising edge
                repeat (BIT_CLKS / 2) @(posedge clk);
            end else begin
                // step to centre of bit 0
                repeat (BIT_CLKS + (BIT_CLKS / 2)) @(posedge clk);
            end

            for (i = 0; i < 8; i++) begin
                got_byte[i] = uart_tx;
                if (i < 7) begin
                    repeat (BIT_CLKS) @(posedge clk);
                end
            end

            // check stop bit at centre
            repeat (BIT_CLKS) @(posedge clk);
            if (uart_tx !== 1'b1) begin
                $error("stop bit not HIGH for byte 0x%02h", exp_byte);
                err_cnt++;
            end

            if (got_byte !== exp_byte) begin
                $error("tx mismatch: got 0x%02h, exp 0x%02h", got_byte, exp_byte);
                err_cnt++;
            end

            // wait for tx_done pulse
            wait (tx_done == 1'b1);
            @(posedge clk);
            if (tx_busy !== 1'b0) begin
                $error("tx_busy stayed high after tx_done");
                err_cnt++;
            end
        end
    endtask

    initial begin
        rst_n = 1'b0;
        tx_start = 1'b0;
        tx_data = 8'h00;

        repeat (10) @(posedge clk);
        if (uart_tx !== 1'b1 || tx_busy !== 1'b0) begin
            $error("bad reset state: uart_tx=%b tx_busy=%b", uart_tx, tx_busy);
            err_cnt++;
        end
        rst_n = 1'b1;

        // start mid-baud-period on purpose to verify WAIT_TICK prevents truncation
        repeat (317) @(posedge clk);
        send_and_check(8'h55, 1'b1);
        send_and_check(8'hA5, 1'b0);
        send_and_check(8'h00, 1'b0);
        send_and_check(8'hFF, 1'b0);

        // check tx_start ignored while busy and verify 0x3C (not 0xEE) is shifted out
        begin
            logic [7:0] busy_got;
            int bi;
            fork
                begin
                    @(posedge clk);
                    tx_data <= 8'h3C;
                    tx_start <= 1'b1;
                    @(posedge clk);
                    tx_start <= 1'b0;
                    repeat (50) @(posedge clk);
                    tx_data <= 8'hEE;
                    tx_start <= 1'b1;
                    @(posedge clk);
                    tx_start <= 1'b0;
                    wait (tx_done == 1'b1);
                end
                begin
                    @(negedge uart_tx);
                    repeat (BIT_CLKS + (BIT_CLKS / 2)) @(posedge clk);
                    for (bi = 0; bi < 8; bi++) begin
                        busy_got[bi] = uart_tx;
                        if (bi < 7) begin
                            repeat (BIT_CLKS) @(posedge clk);
                        end
                    end
                end
            join
            if (busy_got !== 8'h3C) begin
                $error("tx_start while busy corrupted byte: got 0x%02h, exp 0x3C", busy_got);
                err_cnt++;
            end
            repeat (20) @(posedge clk);
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_uart_tx");
        end else begin
            $fatal(1, "FAIL: tb_uart_tx (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule
