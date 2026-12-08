`timescale 1ns / 1ps

// module: ps2_rx
// purpose: synchronized PS/2 keyboard serial receiver (100 MHz system clock).
//          2-FF synchronizes async ps2_clk & ps2_data, glitch-filters ps2_clk,
//          samples 11-bit frames (start=0, 8 data LSB-first, odd parity, stop=1)
//          on ps2_clk falling edges, and guards against truncated frames with a timeout.

module ps2_rx #(
    parameter integer BIT_TIMEOUT = 100_000 // 1 ms at 100 MHz (PS/2 bit ~60-100 us)
)(
    input  wire       clk,
    input  wire       rst_n,

    input  wire       ps2_clk,
    input  wire       ps2_data,

    output reg  [7:0] rx_data,
    output reg        rx_valid, // 1-cycle pulse on valid frame
    output reg        rx_err    // 1-cycle pulse on start/parity/stop/timeout error
);

    // -------------------------------------------------------------------------
    // 2-FF synchronizers for async PS/2 pins (idle HIGH)
    // -------------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) reg clk_meta,  clk_sync;
    (* ASYNC_REG = "TRUE" *) reg data_meta, data_sync;

    always @(posedge clk) begin
        if (!rst_n) begin
            clk_meta  <= 1'b1;
            clk_sync  <= 1'b1;
            data_meta <= 1'b1;
            data_sync <= 1'b1;
        end else begin
            clk_meta  <= ps2_clk;
            clk_sync  <= clk_meta;
            data_meta <= ps2_data;
            data_sync <= data_meta;
        end
    end

    // -------------------------------------------------------------------------
    // 8-sample glitch filter on ps2_clk (~80 ns at 100 MHz) + falling-edge detect
    // -------------------------------------------------------------------------
    reg [7:0] clk_filt;
    reg       clk_clean;
    reg       clk_clean_d;

    wire clk_fall = clk_clean_d && !clk_clean;

    always @(posedge clk) begin
        if (!rst_n) begin
            clk_filt    <= 8'hFF;
            clk_clean   <= 1'b1;
            clk_clean_d <= 1'b1;
        end else begin
            clk_filt    <= {clk_filt[6:0], clk_sync};
            clk_clean_d <= clk_clean;
            if (clk_filt == 8'hFF) begin
                clk_clean <= 1'b1;
            end else if (clk_filt == 8'h00) begin
                clk_clean <= 1'b0;
            end
        end
    end

    // -------------------------------------------------------------------------
    // 11-bit frame shift receiver with odd parity & stop-bit check
    //   bit 0: start (0)
    //   bits 1..8: data[0..7] (LSB first)
    //   bit 9: odd parity (^data ^ parity == 1)
    //   bit 10: stop (1)
    // -------------------------------------------------------------------------
    reg [3:0]  bit_cnt;
    reg [7:0]  shift_data;
    reg        parity_bit;
    reg [16:0] to_cnt;

    wire odd_parity_ok = (^shift_data) ^ parity_bit;

    always @(posedge clk) begin
        if (!rst_n) begin
            bit_cnt    <= 4'd0;
            shift_data <= 8'd0;
            parity_bit <= 1'b0;
            to_cnt     <= 17'd0;
            rx_data    <= 8'd0;
            rx_valid   <= 1'b0;
            rx_err     <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            rx_err   <= 1'b0;

            if (clk_fall) begin
                to_cnt <= 17'd0;

                if (bit_cnt == 4'd0) begin
                    // Start bit must be 0
                    if (data_sync == 1'b0) begin
                        bit_cnt <= 4'd1;
                    end else begin
                        rx_err  <= 1'b1;
                        bit_cnt <= 4'd0;
                    end
                end else if (bit_cnt <= 4'd8) begin
                    // Data bits 0..7, LSB first
                    shift_data <= {data_sync, shift_data[7:1]};
                    bit_cnt    <= bit_cnt + 4'd1;
                end else if (bit_cnt == 4'd9) begin
                    // Odd parity bit
                    parity_bit <= data_sync;
                    bit_cnt    <= 4'd10;
                end else begin
                    // Stop bit (bit 10): must be 1, and odd parity must hold
                    bit_cnt <= 4'd0;
                    if ((data_sync == 1'b1) && odd_parity_ok) begin
                        rx_data  <= shift_data;
                        rx_valid <= 1'b1;
                    end else begin
                        rx_err   <= 1'b1;
                    end
                end
            end else if (bit_cnt != 4'd0) begin
                if (to_cnt == (BIT_TIMEOUT - 1)) begin
                    bit_cnt <= 4'd0;
                    to_cnt  <= 17'd0;
                    rx_err  <= 1'b1;
                end else begin
                    to_cnt <= to_cnt + 17'd1;
                end
            end else begin
                to_cnt <= 17'd0;
            end
        end
    end

endmodule
