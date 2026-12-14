`timescale 1ns / 1ps
`default_nettype none

// module:  baud_gen
// author:  Kuku Dompreh (5707231)
// purpose: generates 16x rx oversampling ticks (div 54) and 1x tx ticks (div 864)
//          from the 100 MHz nexys 4 ddr clock

module baud_gen #(
    parameter RX_DIV = 54,
    parameter OVERSAMPLE = 16
)(
    input wire clk,
    input wire rst_n,
    output reg rx_tick,
    output reg tx_tick
);

    reg [5:0] rx_cnt; // 0..53
    reg [3:0] os_cnt; // 0..15

    always @(posedge clk) begin
        if (!rst_n) begin
            rx_cnt <= 6'd0;
            os_cnt <= 4'd0;
            rx_tick <= 1'b0;
            tx_tick <= 1'b0;
        end else begin
            rx_tick <= 1'b0;
            tx_tick <= 1'b0;

            if (rx_cnt == RX_DIV - 1) begin
                rx_cnt <= 6'd0;
                rx_tick <= 1'b1;

                if (os_cnt == OVERSAMPLE - 1) begin
                    os_cnt <= 4'd0;
                    tx_tick <= 1'b1;
                end else begin
                    os_cnt <= os_cnt + 4'd1;
                end
            end else begin
                rx_cnt <= rx_cnt + 6'd1;
            end
        end
    end

endmodule

`default_nettype wire
