`timescale 1ns / 1ps
`default_nettype none

// module:  link_ctrl
// author:  Kuku Dompreh (5707231)
// purpose: layer-2 packet framing over uart_tx/uart_rx;
//          wraps packets into 9 bytes (0xA5 sync + opcode + seq + 5-byte payload + crc-8),
//          handles ack/retries, duplicate filtering, inter-byte timeout, and link-lost watchdog

module link_ctrl #(
    parameter INTERBYTE_TO = 100_000, // 1 ms at 100 MHz
    parameter ACK_TO = 1_000_000, // 10 ms wait before retry
    parameter LINK_TO = 50_000_000, // 500 ms with no valid packet = link lost
    parameter MAX_RETRIES = 3
)(
    input wire clk,
    input wire rst_n,

    // layer-1 uart interface
    output reg tx_start,
    output reg [7:0] tx_data,
    input wire tx_busy,
    input wire [7:0] rx_data,
    input wire rx_valid,
    input wire rx_frame_err,

    // layer-3 game interface
    input wire pkt_tx_req,
    input wire [7:0] pkt_tx_op,
    input wire [39:0] pkt_tx_pay,
    output wire pkt_tx_busy,

    output reg pkt_rx_valid,
    output reg [7:0] pkt_rx_op,
    output reg [39:0] pkt_rx_pay,

    output reg link_ok, // goes high once we see a good packet
    output reg [7:0] link_err_cnt, // saturates at 255
    output wire pkt_tx_fail // 1-cycle pulse when reliable tx exhausts MAX_RETRIES
);

    // 9-byte frame layout:
    // [0] 0xA5 sync, [1] opcode, [2] seq num, [3..7] 5-byte payload, [8] crc-8

    localparam [7:0] SYNC_BYTE = 8'hA5;
    localparam [7:0] OP_ACK = 8'h01;
    localparam [7:0] OP_RESYNC_REQ = 8'h02;
    localparam [7:0] OP_SYNC_STATE = 8'h20;

    // rx parser states
    localparam RX_WAIT_SYNC = 1'b0;
    localparam RX_RECV = 1'b1;

    // tx reliability states
    localparam [1:0] TX_IDLE = 2'd0;
    localparam [1:0] TX_SENDING = 2'd1;
    localparam [1:0] TX_WAIT_ACK = 2'd2;

    // physical 9-byte pusher states
    localparam [1:0] PHY_IDLE = 2'd0;
    localparam [1:0] PHY_LOAD = 2'd1;
    localparam [1:0] PHY_WAIT_START = 2'd2;
    localparam [1:0] PHY_WAIT_DONE = 2'd3;

    // rx parser signals
    reg rx_state;
    reg [3:0] rx_idx; // tracks which byte of the 9-byte frame we're on (0-8)
    reg [7:0] rx_op_buf;
    reg [7:0] rx_seq_buf;
    reg [39:0] rx_pay_buf;
    reg [7:0] rx_crc; // running crc as bytes come in
    reg [17:0] ib_cnt; // inter-byte timeout counter
    reg rx_seq_init; // 0 until we receive the very first reliable packet
    reg [7:0] last_rx_seq; // used to drop duplicate retries

    // 1-cycle pulses from rx block to tx / watchdog
    reg rx_need_ack;
    reg [7:0] rx_ack_seq;
    reg rx_got_ack;
    reg [7:0] rx_got_ack_seq;
    reg rx_pkt_good;
    reg rx_err_pulse;

    // tx reliability signals
    reg [1:0] tx_state;
    reg [7:0] tx_op_reg;
    reg [7:0] tx_seq_reg;
    reg [7:0] tx_seq_next; // increments for each new outbound packet
    reg [39:0] tx_pay_reg;
    reg tx_send_req; // tells phy pusher to send the latched game packet
    reg [1:0] retry_cnt;
    reg [20:0] ack_cnt; // ack timeout counter
    reg tx_err_pulse;

    // latched ack request (held until phy pusher is free)
    reg ack_pending;
    reg [7:0] ack_seq_pending;

    // phy pusher signals
    reg [1:0] phy_state;
    reg [3:0] phy_idx; // byte index 0-8 being sent to uart_tx
    reg phy_is_game; // 1 = sending game packet, 0 = sending ack
    reg [7:0] phy_op;
    reg [7:0] phy_seq;
    reg [39:0] phy_pay;
    reg [7:0] phy_crc;
    reg [7:0] phy_cur_byte;

    // link watchdog counter
    reg [25:0] link_cnt;

    wire phy_game_done;
    wire link_lost_pulse = link_ok && !rx_pkt_good && (link_cnt == LINK_TO - 1);

    assign pkt_tx_busy = (tx_state != TX_IDLE);
    assign pkt_tx_fail = tx_err_pulse;

    // high on the exact cycle the phy finishes sending byte 8 of a game packet
    assign phy_game_done = (phy_state == PHY_WAIT_DONE) && !tx_busy && (phy_idx == 4'd8) && phy_is_game;

    // crc-8 helper (poly 0x07, init 0x00)
    // xors next byte in and shifts 8 times, xor'ing with 0x07 whenever msb is 1
    function [7:0] crc8_byte;
        input [7:0] crc_in;
        input [7:0] data_in;
        integer i;
        reg [7:0] c;
        begin
            c = crc_in ^ data_in;
            for (i = 0; i < 8; i = i + 1) begin
                if (c[7]) begin
                    c = {c[6:0], 1'b0} ^ 8'h07;
                end
                else begin
                    c = {c[6:0], 1'b0};
                end
            end
            crc8_byte = c;
        end
    endfunction

    // picks which byte of the 9-byte frame goes to uart_tx next
    always @(*) begin
        case (phy_idx)
            4'd0: phy_cur_byte = SYNC_BYTE;
            4'd1: phy_cur_byte = phy_op;
            4'd2: phy_cur_byte = phy_seq;
            4'd3: phy_cur_byte = phy_pay[7:0];
            4'd4: phy_cur_byte = phy_pay[15:8];
            4'd5: phy_cur_byte = phy_pay[23:16];
            4'd6: phy_cur_byte = phy_pay[31:24];
            4'd7: phy_cur_byte = phy_pay[39:32];
            4'd8: phy_cur_byte = phy_crc;
            default: phy_cur_byte = 8'h00;
        endcase
    end

    // rx frame parser, crc check and duplicate filter

    always @(posedge clk) begin
        if (!rst_n) begin
            rx_state <= RX_WAIT_SYNC;
            rx_idx <= 4'd0;
            rx_op_buf <= 8'd0;
            rx_seq_buf <= 8'd0;
            rx_pay_buf <= 40'd0;
            rx_crc <= 8'd0;
            ib_cnt <= 18'd0;
            rx_seq_init <= 1'b0;
            last_rx_seq <= 8'd0;
            pkt_rx_valid <= 1'b0;
            pkt_rx_op <= 8'd0;
            pkt_rx_pay <= 40'd0;
            rx_need_ack <= 1'b0;
            rx_ack_seq <= 8'd0;
            rx_got_ack <= 1'b0;
            rx_got_ack_seq <= 8'd0;
            rx_pkt_good <= 1'b0;
            rx_err_pulse <= 1'b0;
        end
        else begin
            // default 1-cycle pulses low
            pkt_rx_valid <= 1'b0;
            rx_need_ack <= 1'b0;
            rx_got_ack <= 1'b0;
            rx_pkt_good <= 1'b0;
            rx_err_pulse <= 1'b0;

            // clear duplicate-sequence memory on link timeout so a rebooted peer is never dropped
            if (link_lost_pulse) begin
                rx_seq_init <= 1'b0;
            end

            if (rx_frame_err) begin
                // bad stop bit from uart_rx, abort current frame
                rx_state <= RX_WAIT_SYNC;
                ib_cnt <= 18'd0;
                rx_err_pulse <= 1'b1;
            end
            else begin
                case (rx_state)
                    RX_WAIT_SYNC: begin
                        ib_cnt <= 18'd0;
                        if (rx_valid && (rx_data == SYNC_BYTE)) begin
                            rx_crc <= crc8_byte(8'h00, SYNC_BYTE);
                            rx_idx <= 4'd1;
                            rx_state <= RX_RECV;
                        end
                    end

                    RX_RECV: begin
                        if (rx_valid) begin
                            ib_cnt <= 18'd0;

                            if (rx_idx < 4'd8) begin
                                // collect opcode, seq, and 5 payload bytes
                                rx_crc <= crc8_byte(rx_crc, rx_data);
                                rx_idx <= rx_idx + 4'd1;

                                case (rx_idx)
                                    4'd1: rx_op_buf <= rx_data;
                                    4'd2: rx_seq_buf <= rx_data;
                                    4'd3: rx_pay_buf[7:0] <= rx_data;
                                    4'd4: rx_pay_buf[15:8] <= rx_data;
                                    4'd5: rx_pay_buf[23:16] <= rx_data;
                                    4'd6: rx_pay_buf[31:24] <= rx_data;
                                    4'd7: rx_pay_buf[39:32] <= rx_data;
                                    default: ;
                                endcase
                            end
                            else begin
                                // byte 8 is the crc, compare against our calculated one
                                rx_state <= RX_WAIT_SYNC;

                                if (rx_data == rx_crc) begin
                                    rx_pkt_good <= 1'b1;

                                    if (rx_op_buf == OP_ACK) begin
                                        // ack carries the sequence number in payload byte 0
                                        rx_got_ack <= 1'b1;
                                        rx_got_ack_seq <= rx_pay_buf[7:0];
                                    end
                                    else if (rx_op_buf == OP_SYNC_STATE) begin
                                        // state sync / heartbeat doesn't need ack or dedup
                                        pkt_rx_valid <= 1'b1;
                                        pkt_rx_op <= rx_op_buf;
                                        pkt_rx_pay <= rx_pay_buf;
                                    end
                                    else begin
                                        // reliable packet: always send ack back; forward if seq is new or RESYNC_REQ (idempotent, survives fast peer reboot)
                                        rx_need_ack <= 1'b1;
                                        rx_ack_seq <= rx_seq_buf;

                                        if (!rx_seq_init || (rx_seq_buf != last_rx_seq) || (rx_op_buf == OP_RESYNC_REQ)) begin
                                            rx_seq_init <= 1'b1;
                                            last_rx_seq <= rx_seq_buf;
                                            pkt_rx_valid <= 1'b1;
                                            pkt_rx_op <= rx_op_buf;
                                            pkt_rx_pay <= rx_pay_buf;
                                        end
                                    end
                                end
                                else begin
                                    rx_err_pulse <= 1'b1; // crc mismatch, drop packet
                                end
                            end
                        end
                        else if (ib_cnt == INTERBYTE_TO - 1) begin
                            // sender stalled mid-packet
                            rx_state <= RX_WAIT_SYNC;
                            ib_cnt <= 18'd0;
                            rx_err_pulse <= 1'b1;
                        end
                        else begin
                            ib_cnt <= ib_cnt + 18'd1;
                        end
                    end

                    default: begin
                        rx_state <= RX_WAIT_SYNC;
                    end
                endcase
            end
        end
    end

    // tx reliability fsm + 9-byte phy pusher
    // kept in one block since both touch ack_pending and tx_send_req

    always @(posedge clk) begin
        if (!rst_n) begin
            tx_state <= TX_IDLE;
            tx_op_reg <= 8'd0;
            tx_seq_reg <= 8'd0;
            tx_seq_next <= 8'd1;
            tx_pay_reg <= 40'd0;
            tx_send_req <= 1'b0;
            retry_cnt <= 2'd0;
            ack_cnt <= 21'd0;
            tx_err_pulse <= 1'b0;
            ack_pending <= 1'b0;
            ack_seq_pending <= 8'd0;
            phy_state <= PHY_IDLE;
            phy_idx <= 4'd0;
            phy_is_game <= 1'b0;
            phy_op <= 8'd0;
            phy_seq <= 8'd0;
            phy_pay <= 40'd0;
            phy_crc <= 8'd0;
            tx_start <= 1'b0;
            tx_data <= 8'd0;
        end
        else begin
            tx_start <= 1'b0;
            tx_err_pulse <= 1'b0;

            // physical 9-byte pusher (acks go first so both boards don't deadlock)
            case (phy_state)
                PHY_IDLE: begin
                    if (ack_pending) begin
                        ack_pending <= 1'b0;
                        phy_is_game <= 1'b0;
                        phy_op <= OP_ACK;
                        phy_seq <= 8'd0;
                        phy_pay <= {32'd0, ack_seq_pending};
                        phy_idx <= 4'd0;
                        phy_crc <= 8'd0;
                        phy_state <= PHY_LOAD;
                    end
                    else if (tx_send_req) begin
                        tx_send_req <= 1'b0;
                        phy_is_game <= 1'b1;
                        phy_op <= tx_op_reg;
                        phy_seq <= tx_seq_reg;
                        phy_pay <= tx_pay_reg;
                        phy_idx <= 4'd0;
                        phy_crc <= 8'd0;
                        phy_state <= PHY_LOAD;
                    end
                end

                PHY_LOAD: begin
                    if (!tx_busy) begin
                        tx_data <= phy_cur_byte;
                        tx_start <= 1'b1;
                        if (phy_idx < 4'd8) begin
                            phy_crc <= crc8_byte(phy_crc, phy_cur_byte);
                        end
                        phy_state <= PHY_WAIT_START;
                    end
                end

                PHY_WAIT_START: begin
                    // wait for uart_tx to see tx_start and pull tx_busy high
                    if (tx_busy) begin
                        phy_state <= PHY_WAIT_DONE;
                    end
                end

                PHY_WAIT_DONE: begin
                    if (!tx_busy) begin
                        if (phy_idx == 4'd8) begin
                            phy_state <= PHY_IDLE;
                        end
                        else begin
                            phy_idx <= phy_idx + 4'd1;
                            phy_state <= PHY_LOAD;
                        end
                    end
                end

                default: begin
                    phy_state <= PHY_IDLE;
                end
            endcase

            // put this after PHY_IDLE so if rx_need_ack fires on the same cycle
            // an old ack_pending is cleared, we don't accidentally drop the new one
            if (rx_need_ack) begin
                ack_pending <= 1'b1;
                ack_seq_pending <= rx_ack_seq;
            end

            // reliable game tx controller
            case (tx_state)
                TX_IDLE: begin
                    if (pkt_tx_req) begin
                        tx_op_reg <= pkt_tx_op;
                        tx_pay_reg <= pkt_tx_pay;
                        if ((pkt_tx_op == OP_SYNC_STATE) || (pkt_tx_op == OP_ACK)) begin
                            // fire-and-forget packets must not advance reliable sequence numbers
                            tx_seq_reg <= 8'd0;
                        end else begin
                            tx_seq_reg <= tx_seq_next;
                            tx_seq_next <= tx_seq_next + 8'd1;
                        end
                        retry_cnt <= 2'd0;
                        tx_send_req <= 1'b1;
                        tx_state <= TX_SENDING;
                    end
                end

                TX_SENDING: begin
                    if (phy_game_done) begin
                        if ((tx_op_reg == OP_SYNC_STATE) || (tx_op_reg == OP_ACK)) begin
                            // fire and forget
                            tx_state <= TX_IDLE;
                        end
                        else begin
                            ack_cnt <= 21'd0;
                            tx_state <= TX_WAIT_ACK;
                        end
                    end
                end

                TX_WAIT_ACK: begin
                    if (rx_got_ack && (rx_got_ack_seq == tx_seq_reg)) begin
                        tx_state <= TX_IDLE;
                    end
                    else if (ack_cnt == ACK_TO - 1) begin
                        if (retry_cnt == MAX_RETRIES) begin
                            tx_err_pulse <= 1'b1; // gave up after retries so game fsm doesn't hang
                            tx_state <= TX_IDLE;
                        end
                        else begin
                            retry_cnt <= retry_cnt + 2'd1;
                            tx_send_req <= 1'b1;
                            tx_state <= TX_SENDING;
                        end
                    end
                    else begin
                        ack_cnt <= ack_cnt + 21'd1;
                    end
                end

                default: begin
                    tx_state <= TX_IDLE;
                end
            endcase
        end
    end

    // link-lost watchdog and saturating error counter

    always @(posedge clk) begin
        if (!rst_n) begin
            link_ok <= 1'b0;
            link_cnt <= 26'd0;
            link_err_cnt <= 8'd0;
        end
        else begin
            if (rx_pkt_good) begin
                link_ok <= 1'b1;
                link_cnt <= 26'd0;
            end
            else if (link_ok) begin
                if (link_cnt == LINK_TO - 1) begin
                    link_ok <= 1'b0; // timed out waiting for peer
                end
                else begin
                    link_cnt <= link_cnt + 26'd1;
                end
            end

            if (rx_err_pulse || tx_err_pulse) begin
                if (link_err_cnt != 8'hFF) begin
                    link_err_cnt <= link_err_cnt + 8'd1;
                end
            end
        end
    end

endmodule

`default_nettype wire
