`timescale 1ns / 1ps

// module: uart_rx
// purpose: 8-N-1 LSB-first uart receiver using 16x oversampling ticks
//          validates mid-start bit (glitch rejection) and stop bit (framing error)

module uart_rx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rx_tick,
    input  wire       rx_sync,
    output reg  [7:0] rx_data,
    output reg        rx_valid,
    output reg        rx_frame_err
);

    localparam [2:0] IDLE      = 3'd0;
    localparam [2:0] START     = 3'd1;
    localparam [2:0] DATA      = 3'd2;
    localparam [2:0] STOP      = 3'd3;
    localparam [2:0] WAIT_HIGH = 3'd4;

    reg [2:0] state;
    reg [3:0] tick_cnt;
    reg [2:0] bit_cnt;
    reg [7:0] shift_reg;

    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= IDLE;
            tick_cnt     <= 4'd0;
            bit_cnt      <= 3'd0;
            shift_reg    <= 8'd0;
            rx_data      <= 8'd0;
            rx_valid     <= 1'b0;
            rx_frame_err <= 1'b0;
        end else begin
            rx_valid     <= 1'b0;
            rx_frame_err <= 1'b0;

            case (state)
                IDLE: begin
                    if (rx_sync == 1'b0) begin
                        tick_cnt <= 4'd0;
                        bit_cnt  <= 3'd0;
                        state    <= START;
                    end
                end

                START: begin
                    if (rx_tick) begin
                        if (tick_cnt == 4'd7) begin
                            if (rx_sync == 1'b0) begin
                                tick_cnt <= 4'd0;
                                state    <= DATA;
                            end else begin
                                state <= IDLE; // noise or glitch
                            end
                        end else begin
                            tick_cnt <= tick_cnt + 4'd1;
                        end
                    end
                end

                DATA: begin
                    if (rx_tick) begin
                        if (tick_cnt == 4'd15) begin
                            shift_reg <= {rx_sync, shift_reg[7:1]};
                            tick_cnt  <= 4'd0;

                            if (bit_cnt == 3'd7) begin
                                state <= STOP;
                            end else begin
                                bit_cnt <= bit_cnt + 3'd1;
                            end
                        end else begin
                            tick_cnt <= tick_cnt + 4'd1;
                        end
                    end
                end

                STOP: begin
                    if (rx_tick) begin
                        if (tick_cnt == 4'd15) begin
                            if (rx_sync == 1'b1) begin
                                rx_data  <= shift_reg;
                                rx_valid <= 1'b1;
                                state    <= IDLE;
                            end else begin
                                rx_frame_err <= 1'b1; // bad stop bit
                                state        <= WAIT_HIGH;
                            end
                        end else begin
                            tick_cnt <= tick_cnt + 4'd1;
                        end
                    end
                end

                WAIT_HIGH: begin
                    // wait for line break to clear before listening again
                    if (rx_sync == 1'b1) begin
                        state <= IDLE;
                    end
                end

                default: begin
                    state <= IDLE;
                end
            endcase
        end
    end

endmodule