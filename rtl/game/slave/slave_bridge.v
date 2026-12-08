`timescale 1ns / 1ps

// module: slave_bridge
// purpose: packet bridge between slave_game_fsm/slave_view and a single link_ctrl.
//          provides an 8-entry TX FIFO for outbound PLACE_UPD / ACT_FIRE / RESYNC_REQ,
//          an optional lightweight keepalive (keeps Master's link_ok alive while idle),
//          and a clean 1-cycle parser for inbound SYNC_STATE / SHOT_RES / SHIP_SYNC / SONAR_SYNC.

module slave_bridge #(
    parameter integer KA_PERIOD = 20_000_000 // 200 ms keepalive at 100 MHz (0 = disabled)
)(
    input  wire        clk,
    input  wire        rst_n,

    // Link health from link_ctrl
    input  wire        link_ok,

    // FSM -> Bridge TX enqueue port
    input  wire        tx_push,
    input  wire [7:0]  tx_op,
    input  wire [39:0] tx_pay,
    output wire        tx_full,
    output wire        tx_empty,

    // Layer-2 link_ctrl interface
    output reg         link_tx_req,
    output reg  [7:0]  link_tx_op,
    output reg  [39:0] link_tx_pay,
    input  wire        link_tx_busy,
    input  wire        link_rx_valid,
    input  wire [7:0]  link_rx_op,
    input  wire [39:0] link_rx_pay,

    // Parsed RX outputs: SYNC_STATE (0x20)
    output reg         rx_sync_valid,
    output reg  [1:0]  rx_screen,
    output reg  [1:0]  rx_turn,
    output reg  [1:0]  rx_winner,
    output reg         rx_freeze_p1,
    output reg         rx_freeze_p2,
    output reg  [3:0]  rx_rounds_left,
    output reg         rx_round_lim_en,
    output reg         rx_p1_ready,
    output reg         rx_p2_ready,
    output reg         rx_charge_cnt,
    output reg  [1:0]  rx_sonar_ttl,
    output reg  [2:0]  rx_p1_hp,
    output reg  [2:0]  rx_p2_hp,
    output reg  [2:0]  rx_slot0,
    output reg  [2:0]  rx_slot1,
    output reg  [1:0]  rx_last_skill,
    output reg  [3:0]  rx_last_seq,

    // Parsed RX outputs: SHOT_RES (0x21)
    output reg         rx_shot_valid,
    output reg         rx_shot_shooter_p2,
    output reg  [3:0]  rx_shot_col,
    output reg  [2:0]  rx_shot_row,
    output reg  [1:0]  rx_shot_res,
    output reg  [1:0]  rx_shot_hit_idx,
    output reg  [1:0]  rx_shot_new_hp,

    // Parsed RX outputs: SHIP_SYNC (0x22)
    output reg         rx_ship_valid,
    output reg  [1:0]  rx_ship_idx,
    output reg         rx_ship_is_enemy,
    output reg  [1:0]  rx_ship_dir,
    output reg  [2:0]  rx_ship_hmask,
    output reg         rx_ship_alive,
    output reg  [3:0]  rx_ship_col,
    output reg  [2:0]  rx_ship_row,

    // Parsed RX outputs: SONAR_SYNC (0x23)
    output reg         rx_sonar_valid,
    output reg         rx_sonar_en,
    output reg  [3:0]  rx_sonar_col,
    output reg  [2:0]  rx_sonar_row,
    output reg         rx_sonar_det
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // 8-entry TX FIFO & link_ctrl feeder
    // -------------------------------------------------------------------------
    localparam FEED_IDLE = 1'b0;
    localparam FEED_WAIT = 1'b1; // wait 1 cycle for link_ctrl to assert tx_busy

    reg [47:0] tx_mem [0:7];
    reg [2:0]  tx_wr;
    reg [2:0]  tx_rd;
    reg [3:0]  tx_cnt;
    reg        feed_st;

    reg        link_ok_d;
    wire       link_drop = link_ok_d && !link_ok;

    // Keepalive timer (sends fire-and-forget OP_SYNC_STATE when link_ok and idle
    // so Master's 500 ms link_ok watchdog never times out during player thinking)
    reg [24:0] ka_cnt;
    reg        ka_pend;

    assign tx_empty = (tx_cnt == 4'd0);
    assign tx_full  = (tx_cnt == 4'd8);

    wire do_push = !link_drop && tx_push && !tx_full;
    wire do_pop  = !link_drop && (feed_st == FEED_IDLE) && !link_tx_busy && !tx_empty;
    wire do_ka   = !link_drop && (feed_st == FEED_IDLE) && !link_tx_busy && tx_empty &&
                   ka_pend && link_ok && (KA_PERIOD > 0);

    always @(posedge clk) begin
        if (!rst_n) begin
            link_ok_d   <= 1'b0;
            tx_wr       <= 3'd0;
            tx_rd       <= 3'd0;
            tx_cnt      <= 4'd0;
            feed_st     <= FEED_IDLE;
            ka_cnt      <= 25'd0;
            ka_pend     <= 1'b0;

            link_tx_req <= 1'b0;
            link_tx_op  <= 8'd0;
            link_tx_pay <= 40'd0;
        end else begin
            link_ok_d   <= link_ok;
            link_tx_req <= 1'b0;

            if (link_drop) begin
                // Flush stale queued actions when link disconnects
                tx_wr   <= 3'd0;
                tx_rd   <= 3'd0;
                tx_cnt  <= 4'd0;
                ka_cnt  <= 25'd0;
                ka_pend <= 1'b0;
                if (feed_st == FEED_WAIT) begin
                    feed_st <= FEED_IDLE;
                end
            end else begin
                if (do_push) begin
                    tx_mem[tx_wr] <= {tx_op, tx_pay};
                    tx_wr         <= tx_wr + 3'd1;
                end

                if (do_pop) begin
                    link_tx_req <= 1'b1;
                    link_tx_op  <= tx_mem[tx_rd][47:40];
                    link_tx_pay <= tx_mem[tx_rd][39:0];
                    tx_rd       <= tx_rd + 3'd1;
                    feed_st     <= FEED_WAIT;
                end else if (do_ka) begin
                    link_tx_req <= 1'b1;
                    link_tx_op  <= OP_SYNC_STATE;
                    link_tx_pay <= 40'd0;
                    feed_st     <= FEED_WAIT;
                end else if (feed_st == FEED_WAIT) begin
                    feed_st <= FEED_IDLE;
                end

                case ({do_push, do_pop})
                    2'b10:   tx_cnt <= tx_cnt + 4'd1;
                    2'b01:   tx_cnt <= tx_cnt - 4'd1;
                    default: tx_cnt <= tx_cnt;
                endcase

                // Keepalive counter management
                if (!link_ok || (KA_PERIOD == 0)) begin
                    ka_cnt  <= 25'd0;
                    ka_pend <= 1'b0;
                end else if (do_pop || do_ka) begin
                    ka_cnt  <= 25'd0;
                    ka_pend <= 1'b0;
                end else if (ka_cnt == (KA_PERIOD - 1)) begin
                    ka_cnt  <= 25'd0;
                    ka_pend <= 1'b1;
                end else begin
                    ka_cnt  <= ka_cnt + 25'd1;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Inbound packet parser (1-cycle registered decode)
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            rx_sync_valid      <= 1'b0;
            rx_screen          <= SCR_MENU;
            rx_turn            <= TURN_NONE;
            rx_winner          <= WIN_NONE;
            rx_freeze_p1       <= 1'b0;
            rx_freeze_p2       <= 1'b0;
            rx_rounds_left     <= DEFAULT_ROUNDS;
            rx_round_lim_en    <= 1'b1;
            rx_p1_ready        <= 1'b0;
            rx_p2_ready        <= 1'b0;
            rx_charge_cnt      <= 1'b0;
            rx_sonar_ttl       <= 2'd0;
            rx_p1_hp           <= FLEET_MAX_HP;
            rx_p2_hp           <= FLEET_MAX_HP;
            rx_slot0           <= SKILL_EMPTY;
            rx_slot1           <= SKILL_EMPTY;
            rx_last_skill      <= LAST_SHOVE;
            rx_last_seq        <= 4'd0;

            rx_shot_valid      <= 1'b0;
            rx_shot_shooter_p2 <= 1'b0;
            rx_shot_col        <= 4'd0;
            rx_shot_row        <= 3'd0;
            rx_shot_res        <= SHOT_MISS;
            rx_shot_hit_idx    <= 2'd0;
            rx_shot_new_hp     <= 2'd0;

            rx_ship_valid      <= 1'b0;
            rx_ship_idx        <= 2'd0;
            rx_ship_is_enemy   <= 1'b0;
            rx_ship_dir        <= DIR_E;
            rx_ship_hmask      <= 3'b000;
            rx_ship_alive      <= 1'b1;
            rx_ship_col        <= 4'd0;
            rx_ship_row        <= 3'd0;

            rx_sonar_valid     <= 1'b0;
            rx_sonar_en        <= 1'b0;
            rx_sonar_col       <= 4'd0;
            rx_sonar_row       <= 3'd0;
            rx_sonar_det       <= 1'b0;
        end else begin
            // Default 1-cycle decode strobes low
            rx_sync_valid  <= 1'b0;
            rx_shot_valid  <= 1'b0;
            rx_ship_valid  <= 1'b0;
            rx_sonar_valid <= 1'b0;

            if (link_rx_valid) begin
                case (link_rx_op)
                    OP_SYNC_STATE: begin
                        rx_sync_valid   <= 1'b1;
                        rx_screen       <= `SYNC_SCREEN(link_rx_pay);
                        rx_turn         <= `SYNC_TURN(link_rx_pay);
                        rx_winner       <= `SYNC_WINNER(link_rx_pay);
                        rx_freeze_p1    <= `SYNC_FREEZE_P1(link_rx_pay);
                        rx_freeze_p2    <= `SYNC_FREEZE_P2(link_rx_pay);
                        rx_rounds_left  <= `SYNC_ROUNDS_LEFT(link_rx_pay);
                        rx_round_lim_en <= `SYNC_ROUND_LIM_EN(link_rx_pay);
                        rx_p1_ready     <= `SYNC_P1_READY(link_rx_pay);
                        rx_p2_ready     <= `SYNC_P2_READY(link_rx_pay);
                        rx_charge_cnt   <= `SYNC_CHARGE_CNT(link_rx_pay);
                        rx_sonar_ttl    <= `SYNC_SONAR_TTL(link_rx_pay);
                        rx_p1_hp        <= `SYNC_P1_HP(link_rx_pay);
                        rx_p2_hp        <= `SYNC_P2_HP(link_rx_pay);
                        rx_slot0        <= `SYNC_SLOT0(link_rx_pay);
                        rx_slot1        <= `SYNC_SLOT1(link_rx_pay);
                        rx_last_skill   <= `SYNC_LAST_SKILL(link_rx_pay);
                        rx_last_seq     <= `SYNC_LAST_SEQ(link_rx_pay);
                    end

                    OP_SHOT_RES: begin
                        rx_shot_valid      <= 1'b1;
                        rx_shot_shooter_p2 <= `SHOT_SHOOTER_P2(link_rx_pay);
                        rx_shot_col        <= `SHOT_COL(link_rx_pay);
                        rx_shot_row        <= `SHOT_ROW(link_rx_pay);
                        rx_shot_res        <= `SHOT_RESULT(link_rx_pay);
                        rx_shot_hit_idx    <= `SHOT_HIT_IDX(link_rx_pay);
                        rx_shot_new_hp     <= `SHOT_NEW_HP(link_rx_pay);
                    end

                    OP_SHIP_SYNC: begin
                        rx_ship_valid    <= 1'b1;
                        rx_ship_idx      <= `SHIP_SYNC_IDX(link_rx_pay);
                        rx_ship_is_enemy <= `SHIP_SYNC_ENEMY(link_rx_pay);
                        rx_ship_dir      <= `SHIP_SYNC_DIR(link_rx_pay);
                        rx_ship_hmask    <= `SHIP_SYNC_HMASK(link_rx_pay);
                        rx_ship_alive    <= `SHIP_SYNC_ALIVE(link_rx_pay);
                        rx_ship_col      <= `SHIP_SYNC_COL(link_rx_pay);
                        rx_ship_row      <= `SHIP_SYNC_ROW(link_rx_pay);
                    end

                    OP_SONAR_SYNC: begin
                        rx_sonar_valid <= 1'b1;
                        rx_sonar_en    <= `SONAR_VALID(link_rx_pay);
                        rx_sonar_col   <= `SONAR_COL(link_rx_pay);
                        rx_sonar_row   <= `SONAR_ROW(link_rx_pay);
                        rx_sonar_det   <= `SONAR_DETECTED(link_rx_pay);
                    end

                    default: ;
                endcase
            end
        end
    end

endmodule
