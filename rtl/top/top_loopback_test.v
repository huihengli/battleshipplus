`timescale 1ns / 1ps

// module: top_loopback_test
// purpose: single-board physical loopback test (jumper JA1 -> JA2)
//          press BTNC to send sw[7:0], received byte displays on led[7:0]

module top_loopback_test #(
    parameter DEBOUNCE_MAX = 20'd1_000_000 // 10ms at 100 MHz
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        btn_c,
    input  wire [7:0]  sw,
    output wire [15:0] led,
    output wire        uart_tx,
    input  wire        uart_rx
);

    wire rx_tick;
    wire tx_tick;
    wire rx_sync;
    wire tx_busy;
    wire tx_done;
    wire [7:0] rx_data;
    wire rx_valid;
    wire rx_frame_err;

    // 2-flop sync + debounce signals for BTNC
    (* ASYNC_REG = "TRUE" *) reg btn_meta;
    (* ASYNC_REG = "TRUE" *) reg btn_sync;
    reg [19:0] db_cnt;
    reg btn_clean;
    reg btn_prev; // used for rising edge detect
    wire tx_start;

    // latched bench status indicators
    reg [7:0] rx_byte_reg;
    reg [3:0] rx_cnt;
    reg rx_seen;
    reg err_sticky;

    // button synchroniser and debounce counter
    always @(posedge clk) begin
        if (!rst_n) begin
            btn_meta <= 1'b0;
            btn_sync <= 1'b0;
            db_cnt <= 20'd0;
            btn_clean <= 1'b0;
            btn_prev <= 1'b0;
        end
        else begin
            btn_meta <= btn_c;
            btn_sync <= btn_meta;
            btn_prev <= btn_clean;

            if (btn_sync != btn_clean) begin
                if (db_cnt == DEBOUNCE_MAX - 1) begin
                    btn_clean <= btn_sync;
                    db_cnt <= 20'd0;
                end
                else begin
                    db_cnt <= db_cnt + 20'd1;
                end
            end
            else begin
                db_cnt <= 20'd0;
            end
        end
    end

    // single-cycle pulse on button press (ignored if tx is already busy)
    assign tx_start = btn_clean && !btn_prev && !tx_busy;

    baud_gen u_baud (
        .clk     (clk),
        .rst_n   (rst_n),
        .rx_tick (rx_tick),
        .tx_tick (tx_tick)
    );

    sync_2ff u_sync_rx (
        .clk      (clk),
        .rst_n    (rst_n),
        .async_in (uart_rx),
        .sync_out (rx_sync)
    );

    uart_tx u_tx (
        .clk      (clk),
        .rst_n    (rst_n),
        .tx_tick  (tx_tick),
        .tx_start (tx_start),
        .tx_data  (sw),
        .tx_busy  (tx_busy),
        .tx_done  (tx_done),
        .uart_tx  (uart_tx)
    );

    uart_rx u_rx (
        .clk          (clk),
        .rst_n        (rst_n),
        .rx_tick      (rx_tick),
        .rx_sync      (rx_sync),
        .rx_data      (rx_data),
        .rx_valid     (rx_valid),
        .rx_frame_err (rx_frame_err)
    );

    // hold last received byte and error flag so they're visible on LEDs
    always @(posedge clk) begin
        if (!rst_n) begin
            rx_byte_reg <= 8'd0;
            rx_cnt <= 4'd0;
            rx_seen <= 1'b0;
            err_sticky <= 1'b0;
        end
        else begin
            if (rx_valid) begin
                rx_byte_reg <= rx_data;
                rx_cnt <= rx_cnt + 4'd1;
                rx_seen <= 1'b1;
            end
            if (rx_frame_err) begin
                err_sticky <= 1'b1;
            end
        end
    end

    assign led[7:0] = rx_byte_reg; // last received byte
    assign led[8] = tx_busy;
    assign led[9] = rx_seen; // stays high after first byte arrives
    assign led[10] = err_sticky; // sticky frame error flag
    assign led[11] = rx_sync; // live uart rx line level
    assign led[15:12] = rx_cnt; // wraps every 16 bytes

endmodule