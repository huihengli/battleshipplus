`timescale 1ns / 1ps

// module: uart_tx
// purpose: 8-N-1 LSB-first uart transmitter synced to tx_tick
//          waits for next tx_tick before pulling start bit low to avoid truncation

module uart_tx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tx_tick,
    input  wire       tx_start,
    input  wire [7:0] tx_data,
    output wire       tx_busy,
    output reg        tx_done,
    output reg        uart_tx
);

    localparam [2:0] IDLE      = 3'd0;
    localparam [2:0] WAIT_TICK = 3'd1;
    localparam [2:0] START     = 3'd2;
    localparam [2:0] DATA      = 3'd3;
    localparam [2:0] STOP      = 3'd4;

    reg [2:0] state;
    reg [7:0] shift_reg;
    reg [2:0] bit_cnt;

    assign tx_busy = (state != IDLE);

    always @(posedge clk) begin
        if (!rst_n) begin
            state     <= IDLE;
            shift_reg <= 8'd0;
            bit_cnt   <= 3'd0;
            tx_done   <= 1'b0;
            uart_tx   <= 1'b1;
        end else begin
            tx_done <= 1'b0;

            case (state)
                IDLE: begin
                    uart_tx <= 1'b1;
                    if (tx_start) begin
                        shift_reg <= tx_data;
                        bit_cnt   <= 3'd0;
                        state     <= WAIT_TICK;
                    end
                end

                WAIT_TICK: begin
                    uart_tx <= 1'b1;
                    if (tx_tick) begin
                        uart_tx <= 1'b0; // full-width start bit begins here
                        state   <= START;
                    end
                end

                START: begin
                    if (tx_tick) begin
                        uart_tx   <= shift_reg[0];
                        shift_reg <= {1'b0, shift_reg[7:1]};
                        bit_cnt   <= 3'd0;
                        state     <= DATA;
                    end
                end

                DATA: begin
                    if (tx_tick) begin
                        if (bit_cnt == 3'd7) begin
                            uart_tx <= 1'b1; // stop bit
                            state   <= STOP;
                        end else begin
                            uart_tx   <= shift_reg[0];
                            shift_reg <= {1'b0, shift_reg[7:1]};
                            bit_cnt   <= bit_cnt + 3'd1;
                        end
                    end
                end

                STOP: begin
                    if (tx_tick) begin
                        tx_done <= 1'b1;
                        state   <= IDLE;
                    end
                end

                default: begin
                    state   <= IDLE;
                    uart_tx <= 1'b1;
                end
            endcase
        end
    end

endmodule