`timescale 1ns / 1ps

// module: master_bridge
// purpose: dual-link packet bridge between master_game_fsm and two link_ctrl instances.
//          provides per-link 16-entry TX FIFOs, 4-entry RX FIFOs (so simultaneous P1/P2
//          packets are never dropped), and a 100 ms SYNC_STATE periodic heartbeat.

module master_bridge #(
    parameter integer HB_PERIOD = 10_000_000 // 100 ms at 100 MHz
)(
    input  wire        clk,
    input  wire        rst_n,

    // Live SYNC_STATE payload for periodic heartbeat
    input  wire [39:0] sync_state_pay,

    // FSM -> Bridge TX enqueue ports
    input  wire        p1_tx_push,
    input  wire [7:0]  p1_tx_op,
    input  wire [39:0] p1_tx_pay,
    output wire        p1_tx_full,

    input  wire        p2_tx_push,
    input  wire [7:0]  p2_tx_op,
    input  wire [39:0] p2_tx_pay,
    output wire        p2_tx_full,

    // Bridge -> FSM RX dequeue ports
    output wire        p1_rx_valid,
    output wire [7:0]  p1_rx_op,
    output wire [39:0] p1_rx_pay,
    input  wire        p1_rx_pop,

    output wire        p2_rx_valid,
    output wire [7:0]  p2_rx_op,
    output wire [39:0] p2_rx_pay,
    input  wire        p2_rx_pop,

    // Layer-2 link_ctrl port 1 (P1)
    output reg         link_p1_tx_req,
    output reg  [7:0]  link_p1_tx_op,
    output reg  [39:0] link_p1_tx_pay,
    input  wire        link_p1_tx_busy,
    input  wire        link_p1_rx_valid,
    input  wire [7:0]  link_p1_rx_op,
    input  wire [39:0] link_p1_rx_pay,

    // Layer-2 link_ctrl port 2 (P2)
    output reg         link_p2_tx_req,
    output reg  [7:0]  link_p2_tx_op,
    output reg  [39:0] link_p2_tx_pay,
    input  wire        link_p2_tx_busy,
    input  wire        link_p2_rx_valid,
    input  wire [7:0]  link_p2_rx_op,
    input  wire [39:0] link_p2_rx_pay
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // Periodic heartbeat timer (100 ms default)
    // -------------------------------------------------------------------------
    reg [23:0] hb_cnt;
    reg        hb_p1_pend;
    reg        hb_p2_pend;
    wire       hb_tick = (hb_cnt == HB_PERIOD - 1);

    // -------------------------------------------------------------------------
    // Link 1 (P1) 16-entry TX FIFO & 4-entry RX FIFO
    // -------------------------------------------------------------------------
    reg [47:0] p1_tx_mem [0:15];
    reg [3:0]  p1_tx_wr;
    reg [3:0]  p1_tx_rd;
    reg [4:0]  p1_tx_cnt;
    reg [1:0]  p1_feed_st;

    wire p1_tx_empty = (p1_tx_cnt == 5'd0);
    assign p1_tx_full = (p1_tx_cnt == 5'd16);

    reg [47:0] p1_rx_mem [0:3];
    reg [1:0]  p1_rx_wr;
    reg [1:0]  p1_rx_rd;
    reg [2:0]  p1_rx_cnt;

    wire p1_rx_empty = (p1_rx_cnt == 3'd0);
    wire p1_rx_full  = (p1_rx_cnt == 3'd4);
    assign p1_rx_valid = !p1_rx_empty;
    assign p1_rx_op    = p1_rx_mem[p1_rx_rd][47:40];
    assign p1_rx_pay   = p1_rx_mem[p1_rx_rd][39:0];

    // -------------------------------------------------------------------------
    // Link 2 (P2) 16-entry TX FIFO & 4-entry RX FIFO
    // -------------------------------------------------------------------------
    reg [47:0] p2_tx_mem [0:15];
    reg [3:0]  p2_tx_wr;
    reg [3:0]  p2_tx_rd;
    reg [4:0]  p2_tx_cnt;
    reg [1:0]  p2_feed_st;

    wire p2_tx_empty = (p2_tx_cnt == 5'd0);
    assign p2_tx_full = (p2_tx_cnt == 5'd16);

    reg [47:0] p2_rx_mem [0:3];
    reg [1:0]  p2_rx_wr;
    reg [1:0]  p2_rx_rd;
    reg [2:0]  p2_rx_cnt;

    wire p2_rx_empty = (p2_rx_cnt == 3'd0);
    wire p2_rx_full  = (p2_rx_cnt == 3'd4);
    assign p2_rx_valid = !p2_rx_empty;
    assign p2_rx_op    = p2_rx_mem[p2_rx_rd][47:40];
    assign p2_rx_pay   = p2_rx_mem[p2_rx_rd][39:0];

    localparam [1:0] FEED_IDLE = 2'd0;
    localparam [1:0] FEED_WAIT = 2'd1; // wait 1 cycle for link_ctrl to assert tx_busy

    wire p1_do_push = p1_tx_push && !p1_tx_full;
    wire p1_do_pop  = (p1_feed_st == FEED_IDLE) && !link_p1_tx_busy && !p1_tx_empty;
    wire p1_do_hb   = (p1_feed_st == FEED_IDLE) && !link_p1_tx_busy && p1_tx_empty && hb_p1_pend;

    wire p2_do_push = p2_tx_push && !p2_tx_full;
    wire p2_do_pop  = (p2_feed_st == FEED_IDLE) && !link_p2_tx_busy && !p2_tx_empty;
    wire p2_do_hb   = (p2_feed_st == FEED_IDLE) && !link_p2_tx_busy && p2_tx_empty && hb_p2_pend;

    wire p1_rx_do_push = link_p1_rx_valid && !p1_rx_full;
    wire p1_rx_do_pop  = p1_rx_pop && !p1_rx_empty;

    wire p2_rx_do_push = link_p2_rx_valid && !p2_rx_full;
    wire p2_rx_do_pop  = p2_rx_pop && !p2_rx_empty;

    always @(posedge clk) begin
        if (!rst_n) begin
            hb_cnt         <= 24'd0;
            hb_p1_pend     <= 1'b0;
            hb_p2_pend     <= 1'b0;

            p1_tx_wr       <= 4'd0;
            p1_tx_rd       <= 4'd0;
            p1_tx_cnt      <= 5'd0;
            p1_feed_st     <= FEED_IDLE;
            link_p1_tx_req <= 1'b0;
            link_p1_tx_op  <= 8'd0;
            link_p1_tx_pay <= 40'd0;

            p2_tx_wr       <= 4'd0;
            p2_tx_rd       <= 4'd0;
            p2_tx_cnt      <= 5'd0;
            p2_feed_st     <= FEED_IDLE;
            link_p2_tx_req <= 1'b0;
            link_p2_tx_op  <= 8'd0;
            link_p2_tx_pay <= 40'd0;

            p1_rx_wr       <= 2'd0;
            p1_rx_rd       <= 2'd0;
            p1_rx_cnt      <= 3'd0;

            p2_rx_wr       <= 2'd0;
            p2_rx_rd       <= 2'd0;
            p2_rx_cnt      <= 3'd0;
        end else begin
            // Default 1-cycle link tx_req pulses low
            link_p1_tx_req <= 1'b0;
            link_p2_tx_req <= 1'b0;

            // Heartbeat timer
            if (hb_tick) begin
                hb_cnt     <= 24'd0;
                hb_p1_pend <= 1'b1;
                hb_p2_pend <= 1'b1;
            end else begin
                hb_cnt <= hb_cnt + 24'd1;
            end

            // ----- Link 1 TX FIFO & feeder -----
            if (p1_do_push) begin
                p1_tx_mem[p1_tx_wr] <= {p1_tx_op, p1_tx_pay};
                p1_tx_wr            <= p1_tx_wr + 4'd1;
            end

            if (p1_do_pop) begin
                link_p1_tx_req <= 1'b1;
                link_p1_tx_op  <= p1_tx_mem[p1_tx_rd][47:40];
                link_p1_tx_pay <= p1_tx_mem[p1_tx_rd][39:0];
                p1_tx_rd       <= p1_tx_rd + 4'd1;
                p1_feed_st     <= FEED_WAIT;
                if (p1_tx_mem[p1_tx_rd][47:40] == OP_SYNC_STATE) begin
                    hb_p1_pend <= 1'b0;
                end
            end else if (p1_do_hb) begin
                link_p1_tx_req <= 1'b1;
                link_p1_tx_op  <= OP_SYNC_STATE;
                link_p1_tx_pay <= sync_state_pay;
                hb_p1_pend     <= 1'b0;
                p1_feed_st     <= FEED_WAIT;
            end else if (p1_feed_st == FEED_WAIT) begin
                p1_feed_st <= FEED_IDLE;
            end

            case ({p1_do_push, p1_do_pop})
                2'b10:   p1_tx_cnt <= p1_tx_cnt + 5'd1;
                2'b01:   p1_tx_cnt <= p1_tx_cnt - 5'd1;
                default: p1_tx_cnt <= p1_tx_cnt;
            endcase

            // ----- Link 2 TX FIFO & feeder -----
            if (p2_do_push) begin
                p2_tx_mem[p2_tx_wr] <= {p2_tx_op, p2_tx_pay};
                p2_tx_wr            <= p2_tx_wr + 4'd1;
            end

            if (p2_do_pop) begin
                link_p2_tx_req <= 1'b1;
                link_p2_tx_op  <= p2_tx_mem[p2_tx_rd][47:40];
                link_p2_tx_pay <= p2_tx_mem[p2_tx_rd][39:0];
                p2_tx_rd       <= p2_tx_rd + 4'd1;
                p2_feed_st     <= FEED_WAIT;
                if (p2_tx_mem[p2_tx_rd][47:40] == OP_SYNC_STATE) begin
                    hb_p2_pend <= 1'b0;
                end
            end else if (p2_do_hb) begin
                link_p2_tx_req <= 1'b1;
                link_p2_tx_op  <= OP_SYNC_STATE;
                link_p2_tx_pay <= sync_state_pay;
                hb_p2_pend     <= 1'b0;
                p2_feed_st     <= FEED_WAIT;
            end else if (p2_feed_st == FEED_WAIT) begin
                p2_feed_st <= FEED_IDLE;
            end

            case ({p2_do_push, p2_do_pop})
                2'b10:   p2_tx_cnt <= p2_tx_cnt + 5'd1;
                2'b01:   p2_tx_cnt <= p2_tx_cnt - 5'd1;
                default: p2_tx_cnt <= p2_tx_cnt;
            endcase

            // ----- Link 1 RX FIFO -----
            if (p1_rx_do_push) begin
                p1_rx_mem[p1_rx_wr] <= {link_p1_rx_op, link_p1_rx_pay};
                p1_rx_wr            <= p1_rx_wr + 2'd1;
            end
            if (p1_rx_do_pop) begin
                p1_rx_rd <= p1_rx_rd + 2'd1;
            end
            case ({p1_rx_do_push, p1_rx_do_pop})
                2'b10:   p1_rx_cnt <= p1_rx_cnt + 3'd1;
                2'b01:   p1_rx_cnt <= p1_rx_cnt - 3'd1;
                default: p1_rx_cnt <= p1_rx_cnt;
            endcase

            // ----- Link 2 RX FIFO -----
            if (p2_rx_do_push) begin
                p2_rx_mem[p2_rx_wr] <= {link_p2_rx_op, link_p2_rx_pay};
                p2_rx_wr            <= p2_rx_wr + 2'd1;
            end
            if (p2_rx_do_pop) begin
                p2_rx_rd <= p2_rx_rd + 2'd1;
            end
            case ({p2_rx_do_push, p2_rx_do_pop})
                2'b10:   p2_rx_cnt <= p2_rx_cnt + 3'd1;
                2'b01:   p2_rx_cnt <= p2_rx_cnt - 3'd1;
                default: p2_rx_cnt <= p2_rx_cnt;
            endcase
        end
    end

endmodule
