`timescale 1ns / 1ps
`default_nettype none

// module:  master_bridge
// author:  Huiheng (5697826), Kuku Dompreh (5707231)
// purpose: dual-link packet bridge between master_game_fsm and two link_ctrl instances;
//          uses sync_fifo for 16-entry tx / 4-entry rx buffering, filters slave keepalives,
//          and drives a 100 ms SYNC_STATE heartbeat on both links

module master_bridge #(
    parameter integer HB_PERIOD = 10_000_000 // 100 ms at 100 MHz
)(
    input wire clk,
    input wire rst_n,

    // live SYNC_STATE payload for periodic heartbeat
    input wire [39:0] sync_state_pay,

    // fsm -> bridge tx enqueue ports
    input wire p1_tx_push,
    input wire [7:0] p1_tx_op,
    input wire [39:0] p1_tx_pay,
    output wire p1_tx_full,

    input wire p2_tx_push,
    input wire [7:0] p2_tx_op,
    input wire [39:0] p2_tx_pay,
    output wire p2_tx_full,

    // bridge -> fsm rx dequeue ports
    output wire p1_rx_valid,
    output wire [7:0] p1_rx_op,
    output wire [39:0] p1_rx_pay,
    input wire p1_rx_pop,

    output wire p2_rx_valid,
    output wire [7:0] p2_rx_op,
    output wire [39:0] p2_rx_pay,
    input wire p2_rx_pop,

    // layer-2 link_ctrl port 1 (p1)
    output reg link_p1_tx_req,
    output reg [7:0] link_p1_tx_op,
    output reg [39:0] link_p1_tx_pay,
    input wire link_p1_tx_busy,
    input wire link_p1_rx_valid,
    input wire [7:0] link_p1_rx_op,
    input wire [39:0] link_p1_rx_pay,

    // layer-2 link_ctrl port 2 (p2)
    output reg link_p2_tx_req,
    output reg [7:0] link_p2_tx_op,
    output reg [39:0] link_p2_tx_pay,
    input wire link_p2_tx_busy,
    input wire link_p2_rx_valid,
    input wire [7:0] link_p2_rx_op,
    input wire [39:0] link_p2_rx_pay
);

    `include "game_defs.vh"

    localparam FEED_IDLE = 1'b0;
    localparam FEED_WAIT = 1'b1; // wait 1 cycle for link_ctrl to assert tx_busy

    // periodic heartbeat timer (100 ms default)
    reg [23:0] hb_cnt;
    reg hb_p1_pend;
    reg hb_p2_pend;
    wire hb_tick = (hb_cnt == (HB_PERIOD - 1));

    // link 1 (p1) 16-entry tx fifo and 4-entry rx fifo
    wire [47:0] p1_tx_dout;
    wire p1_tx_empty;
    wire [47:0] p1_rx_dout;
    wire p1_rx_empty;
    wire p1_rx_full_unused;
    reg p1_feed_st;

    wire p1_do_pop = (p1_feed_st == FEED_IDLE) && !link_p1_tx_busy && !p1_tx_empty;
    wire p1_do_hb = (p1_feed_st == FEED_IDLE) && !link_p1_tx_busy && p1_tx_empty && hb_p1_pend;
    // ignore slave keepalive OP_SYNC_STATE packets so they cannot fill the 4-entry RX FIFO
    wire p1_rx_push = link_p1_rx_valid && (link_p1_rx_op != OP_SYNC_STATE);

    sync_fifo #(.DATA_W(48), .ADDR_W(4)) u_p1_tx_fifo (
        .clk(clk),
        .rst_n(rst_n),
        .flush(1'b0),
        .push(p1_tx_push),
        .din({p1_tx_op, p1_tx_pay}),
        .full(p1_tx_full),
        .pop(p1_do_pop),
        .dout(p1_tx_dout),
        .empty(p1_tx_empty)
    );

    sync_fifo #(.DATA_W(48), .ADDR_W(2)) u_p1_rx_fifo (
        .clk(clk),
        .rst_n(rst_n),
        .flush(1'b0),
        .push(p1_rx_push),
        .din({link_p1_rx_op, link_p1_rx_pay}),
        .full(p1_rx_full_unused),
        .pop(p1_rx_pop),
        .dout(p1_rx_dout),
        .empty(p1_rx_empty)
    );

    assign p1_rx_valid = !p1_rx_empty;
    assign p1_rx_op = p1_rx_dout[47:40];
    assign p1_rx_pay = p1_rx_dout[39:0];

    // link 2 (p2) 16-entry tx fifo and 4-entry rx fifo
    wire [47:0] p2_tx_dout;
    wire p2_tx_empty;
    wire [47:0] p2_rx_dout;
    wire p2_rx_empty;
    wire p2_rx_full_unused;
    reg p2_feed_st;

    wire p2_do_pop = (p2_feed_st == FEED_IDLE) && !link_p2_tx_busy && !p2_tx_empty;
    wire p2_do_hb = (p2_feed_st == FEED_IDLE) && !link_p2_tx_busy && p2_tx_empty && hb_p2_pend;
    wire p2_rx_push = link_p2_rx_valid && (link_p2_rx_op != OP_SYNC_STATE);

    sync_fifo #(.DATA_W(48), .ADDR_W(4)) u_p2_tx_fifo (
        .clk(clk),
        .rst_n(rst_n),
        .flush(1'b0),
        .push(p2_tx_push),
        .din({p2_tx_op, p2_tx_pay}),
        .full(p2_tx_full),
        .pop(p2_do_pop),
        .dout(p2_tx_dout),
        .empty(p2_tx_empty)
    );

    sync_fifo #(.DATA_W(48), .ADDR_W(2)) u_p2_rx_fifo (
        .clk(clk),
        .rst_n(rst_n),
        .flush(1'b0),
        .push(p2_rx_push),
        .din({link_p2_rx_op, link_p2_rx_pay}),
        .full(p2_rx_full_unused),
        .pop(p2_rx_pop),
        .dout(p2_rx_dout),
        .empty(p2_rx_empty)
    );

    assign p2_rx_valid = !p2_rx_empty;
    assign p2_rx_op = p2_rx_dout[47:40];
    assign p2_rx_pay = p2_rx_dout[39:0];

    always @(posedge clk) begin
        if (!rst_n) begin
            hb_cnt <= 24'd0;
            hb_p1_pend <= 1'b0;
            hb_p2_pend <= 1'b0;

            p1_feed_st <= FEED_IDLE;
            link_p1_tx_req <= 1'b0;
            link_p1_tx_op <= 8'd0;
            link_p1_tx_pay <= 40'd0;

            p2_feed_st <= FEED_IDLE;
            link_p2_tx_req <= 1'b0;
            link_p2_tx_op <= 8'd0;
            link_p2_tx_pay <= 40'd0;
        end else begin
            // default 1-cycle link tx_req pulses low
            link_p1_tx_req <= 1'b0;
            link_p2_tx_req <= 1'b0;

            // heartbeat timer
            if (hb_tick) begin
                hb_cnt <= 24'd0;
                hb_p1_pend <= 1'b1;
                hb_p2_pend <= 1'b1;
            end else begin
                hb_cnt <= hb_cnt + 24'd1;
            end

            // link 1 tx feeder
            if (p1_do_pop) begin
                link_p1_tx_req <= 1'b1;
                link_p1_tx_op <= p1_tx_dout[47:40];
                link_p1_tx_pay <= p1_tx_dout[39:0];
                p1_feed_st <= FEED_WAIT;
                if (p1_tx_dout[47:40] == OP_SYNC_STATE) begin
                    hb_p1_pend <= 1'b0;
                end
            end else if (p1_do_hb) begin
                link_p1_tx_req <= 1'b1;
                link_p1_tx_op <= OP_SYNC_STATE;
                link_p1_tx_pay <= sync_state_pay;
                hb_p1_pend <= 1'b0;
                p1_feed_st <= FEED_WAIT;
            end else if (p1_feed_st == FEED_WAIT) begin
                p1_feed_st <= FEED_IDLE;
            end

            // link 2 tx feeder
            if (p2_do_pop) begin
                link_p2_tx_req <= 1'b1;
                link_p2_tx_op <= p2_tx_dout[47:40];
                link_p2_tx_pay <= p2_tx_dout[39:0];
                p2_feed_st <= FEED_WAIT;
                if (p2_tx_dout[47:40] == OP_SYNC_STATE) begin
                    hb_p2_pend <= 1'b0;
                end
            end else if (p2_do_hb) begin
                link_p2_tx_req <= 1'b1;
                link_p2_tx_op <= OP_SYNC_STATE;
                link_p2_tx_pay <= sync_state_pay;
                hb_p2_pend <= 1'b0;
                p2_feed_st <= FEED_WAIT;
            end else if (p2_feed_st == FEED_WAIT) begin
                p2_feed_st <= FEED_IDLE;
            end
        end
    end

endmodule

`default_nettype wire
