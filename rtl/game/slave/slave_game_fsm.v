`timescale 1ns / 1ps
`default_nettype none

// module:  slave_game_fsm
// author:  Antoine (5588504)
// purpose: local interaction controller for slave p1 (IS_P2=0, cols a-g) and p2 (IS_P2=1, cols h-n);
//          handles placement controls, battle aiming/firing, link-lost freeze, and auto RESYNC_REQ

module slave_game_fsm #(
    parameter [0:0] IS_P2 = 1'b0,
    parameter integer FIRE_TO = 15_000_000 // 150 ms failsafe timeout on FIRE_WAIT_RES
)(
    input wire clk,
    input wire rst_n,

    // link health and retry-exhaustion pulse from link_ctrl
    input wire link_ok,
    input wire link_tx_fail,

    // ps/2 1-cycle key-press pulses
    input wire key_up,
    input wire key_dn,
    input wire key_lt,
    input wire key_rt,
    input wire key_rot,
    input wire key_sel1,
    input wire key_sel2,
    input wire key_sel3,
    input wire key_tab,
    input wire key_ok,

    // current view state from slave_view
    input wire [35:0] own_ships_flat,
    input wire [62:0] own_ships_seg_flat,
    input wire [1:0] screen,
    input wire [1:0] turn,

    // rx notifications from slave_bridge
    input wire rx_sync_valid,
    input wire [1:0] rx_screen,
    input wire [1:0] rx_turn,
    input wire rx_p1_ready,
    input wire rx_p2_ready,
    input wire rx_shot_valid,
    input wire rx_shot_shooter_p2,

    // tx enqueue interface to slave_bridge
    input wire tx_full,
    output reg tx_push,
    output reg [7:0] tx_op,
    output reg [39:0] tx_pay,

    // local placement write port and resync-clear strobe to slave_view
    output reg local_ship_we,
    output reg [1:0] local_ship_widx,
    output reg [3:0] local_ship_wcol,
    output reg [2:0] local_ship_wrow,
    output reg [1:0] local_ship_wdir,
    output reg resync_clear_en,

    // local ui cursor and state outputs for vga renderer
    output reg [1:0] sel_ship,
    output reg local_ready,
    output reg [3:0] aim_col,
    output reg [2:0] aim_row,
    output wire fire_pending,
    output reg place_err_pulse,
    output wire resync_busy
);

    `include "game_defs.vh"

    localparam [1:0] MY_TURN = IS_P2 ? TURN_P2 : TURN_P1;
    localparam [3:0] OWN_COL_MIN = IS_P2 ? P2_COL_MIN : P1_COL_MIN;
    localparam [3:0] OWN_COL_MAX = IS_P2 ? P2_COL_MAX : P1_COL_MAX;
    localparam [3:0] ENEMY_COL_MIN = IS_P2 ? P1_COL_MIN : P2_COL_MIN;
    localparam [3:0] ENEMY_COL_MAX = IS_P2 ? P1_COL_MAX : P2_COL_MAX;
    localparam [3:0] DEF_AIM_COL = IS_P2 ? 4'd3 : 4'd10;
    localparam [2:0] DEF_AIM_ROW = 3'd3;

    // unpack own 3 ships and expanded segments from slave_view
    wire [3:0] sc [0:2];
    wire [2:0] sr [0:2];
    wire [1:0] sdir [0:2];

    wire [3:0] seg_c0 [0:2];
    wire [2:0] seg_r0 [0:2];
    wire [3:0] seg_c1 [0:2];
    wire [2:0] seg_r1 [0:2];
    wire [3:0] seg_c2 [0:2];
    wire [2:0] seg_r2 [0:2];

    genvar g;
    generate
        for (g = 0; g < 3; g = g + 1) begin : gen_u
            assign sc[g] = own_ships_flat[g*12 + 8 +: 4];
            assign sr[g] = own_ships_flat[g*12 + 5 +: 3];
            assign sdir[g] = own_ships_flat[g*12 + 3 +: 2];

            assign seg_c0[g] = own_ships_seg_flat[g*21 + 17 +: 4];
            assign seg_r0[g] = own_ships_seg_flat[g*21 + 14 +: 3];
            assign seg_c1[g] = own_ships_seg_flat[g*21 + 10 +: 4];
            assign seg_r1[g] = own_ships_seg_flat[g*21 + 7 +: 3];
            assign seg_c2[g] = own_ships_seg_flat[g*21 + 3 +: 4];
            assign seg_r2[g] = own_ships_seg_flat[g*21 + 0 +: 3];
        end
    endgenerate

    // combinational placement candidate generator and bounds/overlap validator
    wire [3:0] cur_col = sc[sel_ship];
    wire [2:0] cur_row = sr[sel_ship];
    wire [1:0] cur_dir = sdir[sel_ship];

    wire plc_move_key = key_up | key_dn | key_lt | key_rt | key_rot;

    reg signed [4:0] cand_sc;
    reg signed [4:0] cand_sr;
    reg [1:0] cand_dir;

    always @(*) begin
        cand_sc = {1'b0, cur_col};
        cand_sr = {2'b00, cur_row};
        cand_dir = cur_dir;

        if (key_up) begin
            cand_sr = {2'b00, cur_row} - 5'sd1;
        end else if (key_dn) begin
            cand_sr = {2'b00, cur_row} + 5'sd1;
        end else if (key_lt) begin
            cand_sc = {1'b0, cur_col} - 5'sd1;
        end else if (key_rt) begin
            cand_sc = {1'b0, cur_col} + 5'sd1;
        end else if (key_rot) begin
            cand_dir = cur_dir + 2'd1; // E -> S -> W -> N -> E
        end
    end

    wire signed [4:0] own_cmin_s = {1'b0, OWN_COL_MIN};
    wire signed [4:0] own_cmax_s = {1'b0, OWN_COL_MAX};
    wire cand_bow_ok = (cand_sc >= own_cmin_s) && (cand_sc <= own_cmax_s) &&
                       (cand_sr >= 5'sd0) && (cand_sr <= 5'sd7);

    wire [1:0] cand_len_unused;
    wire cand_seg2_en;
    wire [3:0] cand_c0, cand_c1, cand_c2;
    wire [2:0] cand_r0, cand_r1, cand_r2;
    wire cand_in_bounds;
    wire cand_qh_unused;
    wire [1:0] cand_qs_unused;

    ship_geom u_cand_geom (
        .owner_p2(IS_P2),
        .ship_idx(sel_ship),
        .bow_col(cand_sc[3:0]),
        .bow_row(cand_sr[2:0]),
        .dir(cand_dir),
        .qry_col(4'd0),
        .qry_row(3'd0),
        .ship_len(cand_len_unused),
        .seg2_en(cand_seg2_en),
        .c0(cand_c0),
        .r0(cand_r0),
        .c1(cand_c1),
        .r1(cand_r1),
        .c2(cand_c2),
        .r2(cand_r2),
        .in_bounds(cand_in_bounds),
        .qry_hit(cand_qh_unused),
        .qry_seg(cand_qs_unused)
    );

    wire [1:0] oth_a = (sel_ship == SHIP_BB) ? SHIP_CR : SHIP_BB;
    wire [1:0] oth_b = (sel_ship == SHIP_PB) ? SHIP_CR : SHIP_PB;
    wire cand_ov_a, cand_ov_b;

    ship_overlap u_cand_ov_a (
        .a_c0(cand_c0),
        .a_r0(cand_r0),
        .a_c1(cand_c1),
        .a_r1(cand_r1),
        .a_c2(cand_c2),
        .a_r2(cand_r2),
        .a_seg2_en(cand_seg2_en),
        .b_c0(seg_c0[oth_a]),
        .b_r0(seg_r0[oth_a]),
        .b_c1(seg_c1[oth_a]),
        .b_r1(seg_r1[oth_a]),
        .b_c2(seg_c2[oth_a]),
        .b_r2(seg_r2[oth_a]),
        .b_seg2_en(oth_a == SHIP_BB),
        .overlap(cand_ov_a)
    );

    ship_overlap u_cand_ov_b (
        .a_c0(cand_c0),
        .a_r0(cand_r0),
        .a_c1(cand_c1),
        .a_r1(cand_r1),
        .a_c2(cand_c2),
        .a_r2(cand_r2),
        .a_seg2_en(cand_seg2_en),
        .b_c0(seg_c0[oth_b]),
        .b_r0(seg_r0[oth_b]),
        .b_c1(seg_c1[oth_b]),
        .b_r1(seg_r1[oth_b]),
        .b_c2(seg_c2[oth_b]),
        .b_r2(seg_r2[oth_b]),
        .b_seg2_en(oth_b == SHIP_BB),
        .overlap(cand_ov_b)
    );

    wire cand_valid = cand_bow_ok && cand_in_bounds && !cand_ov_a && !cand_ov_b;

    // link recovery and fire-pending handshake
    localparam [1:0] FIRE_IDLE = 2'd0;
    localparam [1:0] FIRE_WAIT_RES = 2'd1;
    localparam [1:0] FIRE_WAIT_SYNC = 2'd2;

    reg link_ok_d;
    reg resync_need;
    reg resync_wait_sync;
    reg [1:0] fire_st;
    reg [23:0] fire_to_cnt;

    assign fire_pending = (fire_st != FIRE_IDLE);
    assign resync_busy = resync_wait_sync;

    wire link_rise = link_ok && !link_ok_d;
    wire rx_my_rdy = IS_P2 ? rx_p2_ready : rx_p1_ready;
    wire can_fire_now = key_ok && (turn == MY_TURN) && (fire_st == FIRE_IDLE) && !tx_full;

    always @(posedge clk) begin
        if (!rst_n) begin
            link_ok_d <= 1'b0;
            resync_need <= 1'b0;
            resync_wait_sync <= 1'b0;
            fire_st <= FIRE_IDLE;
            fire_to_cnt <= 24'd0;

            sel_ship <= SHIP_BB;
            local_ready <= 1'b0;
            aim_col <= DEF_AIM_COL;
            aim_row <= DEF_AIM_ROW;

            tx_push <= 1'b0;
            tx_op <= 8'd0;
            tx_pay <= 40'd0;

            local_ship_we <= 1'b0;
            local_ship_widx <= 2'd0;
            local_ship_wcol <= 4'd0;
            local_ship_wrow <= 3'd0;
            local_ship_wdir <= DIR_E;
            resync_clear_en <= 1'b0;

            place_err_pulse <= 1'b0;
        end else begin
            // default 1-cycle strobes low
            link_ok_d <= link_ok;
            tx_push <= 1'b0;
            local_ship_we <= 1'b0;
            resync_clear_en <= 1'b0;
            place_err_pulse <= 1'b0;

            // track link recovery, drop, and retry-exhaustion recovery
            if (!link_ok) begin
                resync_need <= 1'b0;
                resync_wait_sync <= 1'b0;
                fire_st <= FIRE_IDLE;
                fire_to_cnt <= 24'd0;
            end else if (link_rise) begin
                resync_need <= 1'b1;
                fire_st <= FIRE_IDLE;
                fire_to_cnt <= 24'd0;
            end else if (link_tx_fail) begin
                // reliable tx exhausted retries while link_ok=1: unlock fire and resync with master
                fire_st <= FIRE_IDLE;
                fire_to_cnt <= 24'd0;
                resync_need <= 1'b1;
            end else if (fire_st != FIRE_IDLE) begin
                if (fire_to_cnt >= (FIRE_TO - 1)) begin
                    fire_st <= FIRE_IDLE;
                    fire_to_cnt <= 24'd0;
                    resync_need <= 1'b1;
                end else begin
                    fire_to_cnt <= fire_to_cnt + 24'd1;
                end
            end else begin
                fire_to_cnt <= 24'd0;
            end

            // track shot resolution handshake
            if (rx_shot_valid && (rx_shot_shooter_p2 == IS_P2) && (fire_st == FIRE_WAIT_RES)) begin
                fire_st <= FIRE_WAIT_SYNC;
                fire_to_cnt <= 24'd0;
            end

            // track screen changes and resync completion on SYNC_STATE
            if (rx_sync_valid) begin
                resync_wait_sync <= 1'b0;

                if (rx_screen == SCR_MENU) begin
                    sel_ship <= SHIP_BB;
                    local_ready <= 1'b0;
                    aim_col <= DEF_AIM_COL;
                    aim_row <= DEF_AIM_ROW;
                    fire_st <= FIRE_IDLE;
                end else if (rx_screen == SCR_PLACEMENT) begin
                    fire_st <= FIRE_IDLE;
                    if (screen != SCR_PLACEMENT) begin
                        sel_ship <= SHIP_BB;
                        local_ready <= rx_my_rdy;
                        aim_col <= DEF_AIM_COL;
                        aim_row <= DEF_AIM_ROW;
                    end else if (resync_wait_sync) begin
                        local_ready <= rx_my_rdy;
                    end
                end else if (rx_screen == SCR_BATTLE) begin
                    local_ready <= 1'b0;
                    if ((fire_st == FIRE_WAIT_SYNC) || (rx_turn != MY_TURN)) begin
                        fire_st <= FIRE_IDLE;
                    end
                end else begin
                    // SCR_VICTORY
                    local_ready <= 1'b0;
                    fire_st <= FIRE_IDLE;
                end
            end

            // priority 1: automatically send RESYNC_REQ on link recovery or tx failure
            if (link_ok && (resync_need || link_rise) && !tx_full) begin
                tx_push <= 1'b1;
                tx_op <= OP_RESYNC_REQ;
                tx_pay <= 40'd0;
                resync_need <= 1'b0;
                resync_wait_sync <= 1'b1;
                resync_clear_en <= 1'b1;
            end else if (link_ok && !resync_need) begin
                // priority 2: handle local ps/2 inputs (frozen whenever link_ok == 0)
                case (screen)
                    SCR_PLACEMENT: begin
                        if (key_ok) begin
                            if (!tx_full) begin
                                local_ready <= ~local_ready;
                                tx_push <= 1'b1;
                                tx_op <= OP_PLACE_UPD;
                                tx_pay <= `PACK_PLACE_UPD(sel_ship, cur_dir, ~local_ready, cur_col, cur_row);
                            end
                        end else if (!local_ready) begin
                            if (key_sel1) begin
                                sel_ship <= SHIP_BB;
                            end else if (key_sel2) begin
                                sel_ship <= SHIP_CR;
                            end else if (key_sel3) begin
                                sel_ship <= SHIP_PB;
                            end else if (key_tab) begin
                                sel_ship <= (sel_ship == SHIP_PB) ? SHIP_BB : (sel_ship + 2'd1);
                            end else if (plc_move_key) begin
                                if (cand_valid) begin
                                    if (!tx_full) begin
                                        local_ship_we <= 1'b1;
                                        local_ship_widx <= sel_ship;
                                        local_ship_wcol <= cand_sc[3:0];
                                        local_ship_wrow <= cand_sr[2:0];
                                        local_ship_wdir <= cand_dir;

                                        tx_push <= 1'b1;
                                        tx_op <= OP_PLACE_UPD;
                                        tx_pay <= `PACK_PLACE_UPD(sel_ship, cand_dir, 1'b0, cand_sc[3:0], cand_sr[2:0]);
                                    end
                                end else begin
                                    place_err_pulse <= 1'b1;
                                end
                            end
                        end
                    end

                    SCR_BATTLE: begin
                        // reticle movement on opponent's half (allowed anytime during battle)
                        if (key_up && (aim_row > ROW_MIN)) begin
                            aim_row <= aim_row - 3'd1;
                        end else if (key_dn && (aim_row < ROW_MAX)) begin
                            aim_row <= aim_row + 3'd1;
                        end else if (key_lt && (aim_col > ENEMY_COL_MIN)) begin
                            aim_col <= aim_col - 4'd1;
                        end else if (key_rt && (aim_col < ENEMY_COL_MAX)) begin
                            aim_col <= aim_col + 4'd1;
                        end else if (can_fire_now) begin
                            // fire at reticle tile (re-firing previously fired tiles is allowed)
                            tx_push <= 1'b1;
                            tx_op <= OP_ACT_FIRE;
                            tx_pay <= `PACK_ACT_FIRE(aim_col, aim_row);
                            fire_st <= FIRE_WAIT_RES;
                            fire_to_cnt <= 24'd0;
                        end
                    end

                    default: ;
                endcase
            end
        end
    end

endmodule

`default_nettype wire
