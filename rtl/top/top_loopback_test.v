`timescale 1ns / 1ps
`default_nettype none

// module:  top_loopback_test
// author:  Kuku Dompreh (5707231)
// purpose: single-board physical pmod uart loopback test (jumper ja1 -> ja2);
//          press btnc to send sw[7:0], received byte displays on led[7:0]

module top_loopback_test #(
    parameter DEBOUNCE_MAX = 20'd1_000_000 // 10 ms at 100 MHz
)(
    input wire clk,
    input wire rst_n,
    input wire btn_c,
    input wire [7:0] sw,
    output wire [15:0] led,
    output wire uart_tx,
    input wire uart_rx
);

    wire rx_tick;
    wire tx_tick;
    wire rx_sync;
    wire tx_busy;
    wire tx_done;
    wire [7:0] rx_data;
    wire rx_valid;
    wire rx_frame_err;

    // 2-ff async-assert, sync-deassert reset and switch synchronisers
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rst_sync <= 2'b00;
        end else begin
            rst_sync <= {rst_sync[0], 1'b1};
        end
    end
    wire rst_sync_n = rst_sync[1];

    (* ASYNC_REG = "TRUE" *) reg [7:0] sw_meta;
    (* ASYNC_REG = "TRUE" *) reg [7:0] sw_sync;
    always @(posedge clk) begin
        if (!rst_sync_n) begin
            sw_meta <= 8'd0;
            sw_sync <= 8'd0;
        end else begin
            sw_meta <= sw;
            sw_sync <= sw_meta;
        end
    end

    // reusable debouncer and rising-edge pulse generator for btnc
    wire [4:0] btn_pulse;
    wire [4:0] btn_level_unused;
    wire tx_start;

    // latched bench status indicators
    reg [7:0] rx_byte_reg;
    reg [3:0] rx_cnt;
    reg rx_seen;
    reg err_sticky;

    btn_debounce #(
        .DEBOUNCE_MAX(DEBOUNCE_MAX)
    ) u_btn_db (
        .clk(clk),
        .rst_n(rst_sync_n),
        .btn_raw({btn_c, 4'b0000}),
        .btn_pulse(btn_pulse),
        .btn_level(btn_level_unused)
    );

    // single-cycle pulse on button press (ignored if tx is already busy)
    assign tx_start = btn_pulse[4] && !tx_busy;

    baud_gen u_baud (
        .clk(clk),
        .rst_n(rst_sync_n),
        .rx_tick(rx_tick),
        .tx_tick(tx_tick)
    );

    sync_2ff u_sync_rx (
        .clk(clk),
        .rst_n(rst_sync_n),
        .async_in(uart_rx),
        .sync_out(rx_sync)
    );

    uart_tx u_tx (
        .clk(clk),
        .rst_n(rst_sync_n),
        .tx_tick(tx_tick),
        .tx_start(tx_start),
        .tx_data(sw_sync),
        .tx_busy(tx_busy),
        .tx_done(tx_done),
        .uart_tx(uart_tx)
    );

    uart_rx u_rx (
        .clk(clk),
        .rst_n(rst_sync_n),
        .rx_tick(rx_tick),
        .rx_sync(rx_sync),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_frame_err(rx_frame_err)
    );

    // hold last received byte and error flag so they're visible on leds
    always @(posedge clk) begin
        if (!rst_sync_n) begin
            rx_byte_reg <= 8'd0;
            rx_cnt <= 4'd0;
            rx_seen <= 1'b0;
            err_sticky <= 1'b0;
        end else begin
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

`default_nettype wire
