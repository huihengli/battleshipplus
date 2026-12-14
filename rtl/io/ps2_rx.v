`timescale 1ns / 1ps
`default_nettype none

// module:  ps2_rx
// author:  Kuku Dompreh (5707231), Huiheng (5697826)
// purpose: synchronised ps/2 keyboard receiver on the 100 MHz system clock;
//          filters ps2_clk glitches, samples 11-bit frames on falling edges, and checks odd parity

module ps2_rx #(
    parameter integer BIT_TIMEOUT = 100_000 // 1 ms at 100 MHz (ps/2 bit ~60-100 us)
)(
    input wire clk,
    input wire rst_n,

    input wire ps2_clk,
    input wire ps2_data,

    output reg [7:0] rx_data,
    output reg rx_valid, // 1-cycle pulse on valid frame
    output reg rx_err // 1-cycle pulse on start/parity/stop/timeout error
);

    // 2-ff synchronisers for async ps/2 pins (idle high)
    (* ASYNC_REG = "TRUE" *) reg clk_meta, clk_sync;
    (* ASYNC_REG = "TRUE" *) reg data_meta, data_sync;

    always @(posedge clk) begin
        if (!rst_n) begin
            clk_meta <= 1'b1;
            clk_sync <= 1'b1;
            data_meta <= 1'b1;
            data_sync <= 1'b1;
        end else begin
            clk_meta <= ps2_clk;
            clk_sync <= clk_meta;
            data_meta <= ps2_data;
            data_sync <= data_meta;
        end
    end

    // 8-sample glitch filter on ps2_clk (~80 ns at 100 MHz) + falling-edge detect
    reg [7:0] clk_filt;
    reg clk_clean;
    reg clk_clean_d;

    wire clk_fall = clk_clean_d && !clk_clean;

    always @(posedge clk) begin
        if (!rst_n) begin
            clk_filt <= 8'hFF;
            clk_clean <= 1'b1;
            clk_clean_d <= 1'b1;
        end else begin
            clk_filt <= {clk_filt[6:0], clk_sync};
            clk_clean_d <= clk_clean;
            if (clk_filt == 8'hFF) begin
                clk_clean <= 1'b1;
            end else if (clk_filt == 8'h00) begin
                clk_clean <= 1'b0;
            end
        end
    end

    // 11-bit frame shift receiver: bit 0 start(0), 1..8 data lsb-first, 9 odd parity, 10 stop(1)
    reg [3:0] bit_cnt;
    reg [7:0] shift_data;
    reg parity_bit;
    reg [16:0] to_cnt;

    wire odd_parity_ok = (^shift_data) ^ parity_bit;

    always @(posedge clk) begin
        if (!rst_n) begin
            bit_cnt <= 4'd0;
            shift_data <= 8'd0;
            parity_bit <= 1'b0;
            to_cnt <= 17'd0;
            rx_data <= 8'd0;
            rx_valid <= 1'b0;
            rx_err <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            rx_err <= 1'b0;

            if (clk_fall) begin
                to_cnt <= 17'd0;

                if (bit_cnt == 4'd0) begin
                    // start bit must be 0
                    if (data_sync == 1'b0) begin
                        bit_cnt <= 4'd1;
                    end else begin
                        rx_err <= 1'b1;
                        bit_cnt <= 4'd0;
                    end
                end else if (bit_cnt <= 4'd8) begin
                    // data bits 0..7, lsb first
                    shift_data <= {data_sync, shift_data[7:1]};
                    bit_cnt <= bit_cnt + 4'd1;
                end else if (bit_cnt == 4'd9) begin
                    // odd parity bit
                    parity_bit <= data_sync;
                    bit_cnt <= 4'd10;
                end else begin
                    // stop bit (bit 10) must be 1 and odd parity must hold
                    bit_cnt <= 4'd0;
                    if ((data_sync == 1'b1) && odd_parity_ok) begin
                        rx_data <= shift_data;
                        rx_valid <= 1'b1;
                    end else begin
                        rx_err <= 1'b1;
                    end
                end
            end else if (bit_cnt != 4'd0) begin
                if (to_cnt == (BIT_TIMEOUT - 1)) begin
                    bit_cnt <= 4'd0;
                    to_cnt <= 17'd0;
                    rx_err <= 1'b1;
                end else begin
                    to_cnt <= to_cnt + 17'd1;
                end
            end else begin
                to_cnt <= 17'd0;
            end
        end
    end

endmodule

`default_nettype wire
