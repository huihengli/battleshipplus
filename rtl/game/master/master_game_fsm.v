`timescale 1ns / 1ps

// module: master_game_fsm
// purpose: authoritative match controller for Board 3 (Master).
//          manages MENU/PLACEMENT/BATTLE/VICTORY, placement validation, fire resolution,
//          2-slot random card charging, atomic skill execution, victory reveal, and RESYNC_REQ.

module master_game_fsm (
    input  wire         clk,
    input  wire         rst_n,

    // Master PS/2 key-press pulses (1-cycle)
    input  wire         key_start,  // Enter: start match (MENU) or return to menu (VICTORY)
    input  wire         key_mode,   // M / Left / Right: toggle Timed vs Unlimited in MENU
    input  wire         key_slot0,  // '1': cast skill card in slot0 during BATTLE
    input  wire         key_slot1,  // '2': cast skill card in slot1 during BATTLE
    input  wire         key_esc,    // Esc: soft-reset back to MENU from any screen

    // Link status from link_ctrl
    input  wire         link_ok_p1,
    input  wire         link_ok_p2,

    // Bridge RX / TX ports
    input  wire         p1_rx_valid,
    input  wire [7:0]   p1_rx_op,
    input  wire [39:0]  p1_rx_pay,
    output reg          p1_rx_pop,

    input  wire         p2_rx_valid,
    input  wire [7:0]   p2_rx_op,
    input  wire [39:0]  p2_rx_pay,
    output reg          p2_rx_pop,

    output reg          p1_tx_push,
    output reg  [7:0]   p1_tx_op,
    output reg  [39:0]  p1_tx_pay,
    input  wire         p1_tx_full,

    output reg          p2_tx_push,
    output reg  [7:0]   p2_tx_op,
    output reg  [39:0]  p2_tx_pay,
    input  wire         p2_tx_full,

    // PRNG card draw input (1..4)
    input  wire [2:0]   rand_card,

    // master_state read ports
    input  wire [71:0]  ships_flat,
    input  wire [5:0]   ships_alive,
    input  wire [11:0]  ships_hp_flat,
    input  wire [2:0]   p1_hp,
    input  wire [2:0]   p2_hp,
    input  wire [125:0] ships_seg_flat,
    input  wire [1:0]   screen,
    input  wire [1:0]   turn,
    input  wire [1:0]   winner,
    input  wire         round_limit_en,
    input  wire [3:0]   rounds_left,
    input  wire         round_half,
    input  wire         p1_ready,
    input  wire         p2_ready,
    input  wire         freeze_p1,
    input  wire         freeze_p2,
    input  wire [2:0]   slot0,
    input  wire [2:0]   slot1,
    input  wire         charge_move_cnt,
    input  wire [1:0]   last_skill,
    input  wire [3:0]   last_skill_seq,
    input  wire [1:0]   sonar_ttl,
    input  wire [3:0]   sonar_p1_col,
    input  wire [2:0]   sonar_p1_row,
    input  wire         sonar_p1_det,
    input  wire [3:0]   sonar_p2_col,
    input  wire [2:0]   sonar_p2_row,
    input  wire         sonar_p2_det,
    input  wire [39:0]  sync_state_pay,

    // master_state write ports
    output reg          clear_board,
    output reg          p1_ship_we,
    output reg  [1:0]   p1_ship_widx,
    output reg  [3:0]   p1_ship_wcol,
    output reg  [2:0]   p1_ship_wrow,
    output reg  [1:0]   p1_ship_wdir,
    output reg  [2:0]   p1_ship_whmask,

    output reg          p2_ship_we,
    output reg  [1:0]   p2_ship_widx,
    output reg  [3:0]   p2_ship_wcol,
    output reg  [2:0]   p2_ship_wrow,
    output reg  [1:0]   p2_ship_wdir,
    output reg  [2:0]   p2_ship_whmask,

    output reg          mark_we,
    output reg  [3:0]   mark_wcol,
    output reg  [2:0]   mark_wrow,
    output reg  [1:0]   mark_wval,

    output reg          ctrl_we,
    output reg  [1:0]   ctrl_screen_in,
    output reg  [1:0]   ctrl_turn_in,
    output reg  [1:0]   ctrl_winner_in,
    output reg          ctrl_round_lim_en_in,
    output reg  [3:0]   ctrl_rounds_left_in,
    output reg          ctrl_round_half_in,
    output reg          ctrl_p1_ready_in,
    output reg          ctrl_p2_ready_in,
    output reg          ctrl_freeze_p1_in,
    output reg          ctrl_freeze_p2_in,

    output reg          skill_we,
    output reg  [2:0]   skill_slot0_in,
    output reg  [2:0]   skill_slot1_in,
    output reg          skill_charge_cnt_in,
    output reg  [1:0]   skill_last_in,
    output reg  [3:0]   skill_last_seq_in,

    output reg          sonar_we,
    output reg  [1:0]   sonar_ttl_in,
    output reg  [3:0]   sonar_p1_col_in,
    output reg  [2:0]   sonar_p1_row_in,
    output reg          sonar_p1_det_in,
    output reg  [3:0]   sonar_p2_col_in,
    output reg  [2:0]   sonar_p2_row_in,
    output reg          sonar_p2_det_in,

    // master_skills handshake
    output reg          skill_start,
    output reg  [2:0]   skill_type,
    input  wire         skill_done,
    input  wire [2:0]   skill_done_type,
    input  wire         p1_shove_ok,
    input  wire [1:0]   p1_shove_idx,
    input  wire [3:0]   p1_shove_col,
    input  wire [2:0]   p1_shove_row,
    input  wire [1:0]   p1_shove_dir,
    input  wire [2:0]   p1_shove_hmask,
    input  wire         p2_shove_ok,
    input  wire [1:0]   p2_shove_idx,
    input  wire [3:0]   p2_shove_col,
    input  wire [2:0]   p2_shove_row,
    input  wire [1:0]   p2_shove_dir,
    input  wire [2:0]   p2_shove_hmask,
    input  wire         frz_target_p2,
    input  wire         p1_rec_ok,
    input  wire [1:0]   p1_rec_idx,
    input  wire [3:0]   p1_rec_col,
    input  wire [2:0]   p1_rec_row,
    input  wire [1:0]   p1_rec_dir,
    input  wire [2:0]   p1_rec_new_hmask,
    input  wire         p2_rec_ok,
    input  wire [1:0]   p2_rec_idx,
    input  wire [3:0]   p2_rec_col,
    input  wire [2:0]   p2_rec_row,
    input  wire [1:0]   p2_rec_dir,
    input  wire [2:0]   p2_rec_new_hmask,
    input  wire [3:0]   snr_p1_col,
    input  wire [2:0]   snr_p1_row,
    input  wire         snr_p1_det,
    input  wire [3:0]   snr_p2_col,
    input  wire [2:0]   snr_p2_row,
    input  wire         snr_p2_det
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // Unpack master_state ship fields & expanded segments
    // -------------------------------------------------------------------------
    wire [3:0] sc   [0:5];
    wire [2:0] sr   [0:5];
    wire [1:0] sdir [0:5];
    wire [2:0] shm  [0:5];
    wire [1:0] shp  [0:5];

    wire [3:0] seg_c0 [0:5];
    wire [2:0] seg_r0 [0:5];
    wire [3:0] seg_c1 [0:5];
    wire [2:0] seg_r1 [0:5];
    wire [3:0] seg_c2 [0:5];
    wire [2:0] seg_r2 [0:5];

    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_u
            assign sc[g]     = ships_flat[g*12 + 8 +: 4];
            assign sr[g]     = ships_flat[g*12 + 5 +: 3];
            assign sdir[g]   = ships_flat[g*12 + 3 +: 2];
            assign shm[g]    = ships_flat[g*12 + 0 +: 3];
            assign shp[g]    = ships_hp_flat[g*2 +: 2];

            assign seg_c0[g] = ships_seg_flat[g*21 + 17 +: 4];
            assign seg_r0[g] = ships_seg_flat[g*21 + 14 +: 3];
            assign seg_c1[g] = ships_seg_flat[g*21 + 10 +: 4];
            assign seg_r1[g] = ships_seg_flat[g*21 + 7  +: 3];
            assign seg_c2[g] = ships_seg_flat[g*21 + 3  +: 4];
            assign seg_r2[g] = ships_seg_flat[g*21 + 0  +: 3];
        end
    endgenerate

    // -------------------------------------------------------------------------
    // FSM state & working registers
    // -------------------------------------------------------------------------
    localparam [3:0] ST_IDLE          = 4'd0;
    localparam [3:0] ST_SYNC_BCAST    = 4'd1;
    localparam [3:0] ST_INIT_PLACE    = 4'd2;
    localparam [3:0] ST_PLACE_CHECK   = 4'd3;
    localparam [3:0] ST_FIRE_RESOLVE  = 4'd4;
    localparam [3:0] ST_FIRE_SEND     = 4'd5;
    localparam [3:0] ST_SKILL_WAIT    = 4'd6;
    localparam [3:0] ST_SKILL_SEND    = 4'd7;
    localparam [3:0] ST_VICTORY_REV   = 4'd8;
    localparam [3:0] ST_RESYNC_BURST  = 4'd9;

    reg [3:0]  fsm_st;
    reg [2:0]  step_cnt;
    reg        rr_p2;         // round-robin tie-breaker between P1 and P2 RX FIFOs

    // Latched pending Master skill cast (so a key pressed during fire resolution is never lost)
    reg        pend_cast_en;
    reg        pend_cast_slot; // 0 = slot0, 1 = slot1
    reg        active_cast_slot;

    // Latched active packet metadata
    reg        act_from_p2;
    reg [1:0]  plc_idx;
    reg [1:0]  plc_dir;
    reg        plc_rdy;
    reg [3:0]  plc_col;
    reg [2:0]  plc_row;

    // Latched fire resolution results
    reg [3:0]  fire_col;
    reg [2:0]  fire_row;
    reg [1:0]  fire_res;      // SHOT_MISS / SHOT_HIT / SHOT_SUNK
    reg [1:0]  fire_hit_idx;
    reg [1:0]  fire_new_hp;
    reg        fire_ended_game;

    // Latched skill send flags
    reg [2:0]  send_skill_type;
    reg        send_p1_ship_en;
    reg [1:0]  send_p1_ship_idx;
    reg        send_p2_ship_en;
    reg [1:0]  send_p2_ship_idx;

    // -------------------------------------------------------------------------
    // Placement candidate geometry & overlap check (combinational in ST_PLACE_CHECK)
    // -------------------------------------------------------------------------
    wire [1:0] plc_len_unused;
    wire       plc_seg2_en;
    wire [3:0] plc_c0, plc_c1, plc_c2;
    wire [2:0] plc_r0, plc_r1, plc_r2;
    wire       plc_in_bounds;
    wire       plc_qh_unused;
    wire [1:0] plc_qs_unused;

    ship_geom u_plc_geom (
        .owner_p2  (act_from_p2),
        .ship_idx  (plc_idx),
        .bow_col   (plc_col),
        .bow_row   (plc_row),
        .dir       (plc_dir),
        .qry_col   (4'd0),
        .qry_row   (3'd0),
        .ship_len  (plc_len_unused),
        .seg2_en   (plc_seg2_en),
        .c0        (plc_c0),
        .r0        (plc_r0),
        .c1        (plc_c1),
        .r1        (plc_r1),
        .c2        (plc_c2),
        .r2        (plc_r2),
        .in_bounds (plc_in_bounds),
        .qry_hit   (plc_qh_unused),
        .qry_seg   (plc_qs_unused)
    );

    wire [1:0] plc_oa_loc = (plc_idx == SHIP_BB) ? SHIP_CR : SHIP_BB;
    wire [1:0] plc_ob_loc = (plc_idx == SHIP_PB) ? SHIP_CR : SHIP_PB;
    wire [2:0] plc_oa_g   = act_from_p2 ? ({1'b0, plc_oa_loc} + 3'd3) : {1'b0, plc_oa_loc};
    wire [2:0] plc_ob_g   = act_from_p2 ? ({1'b0, plc_ob_loc} + 3'd3) : {1'b0, plc_ob_loc};
    wire       plc_ov_a, plc_ov_b;

    ship_overlap u_plc_ov_a (
        .a_c0(plc_c0), .a_r0(plc_r0), .a_c1(plc_c1), .a_r1(plc_r1), .a_c2(plc_c2), .a_r2(plc_r2), .a_seg2_en(plc_seg2_en),
        .b_c0(seg_c0[plc_oa_g]), .b_r0(seg_r0[plc_oa_g]),
        .b_c1(seg_c1[plc_oa_g]), .b_r1(seg_r1[plc_oa_g]),
        .b_c2(seg_c2[plc_oa_g]), .b_r2(seg_r2[plc_oa_g]), .b_seg2_en(plc_oa_loc == SHIP_BB),
        .overlap(plc_ov_a)
    );

    ship_overlap u_plc_ov_b (
        .a_c0(plc_c0), .a_r0(plc_r0), .a_c1(plc_c1), .a_r1(plc_r1), .a_c2(plc_c2), .a_r2(plc_r2), .a_seg2_en(plc_seg2_en),
        .b_c0(seg_c0[plc_ob_g]), .b_r0(seg_r0[plc_ob_g]),
        .b_c1(seg_c1[plc_ob_g]), .b_r1(seg_r1[plc_ob_g]),
        .b_c2(seg_c2[plc_ob_g]), .b_r2(seg_r2[plc_ob_g]), .b_seg2_en(plc_ob_loc == SHIP_BB),
        .overlap(plc_ov_b)
    );

    wire plc_valid = plc_in_bounds && !plc_ov_a && !plc_ov_b;

    // -------------------------------------------------------------------------
    // Combinational fire hit check against the defender's 3 ships
    // -------------------------------------------------------------------------
    wire [2:0] def_g0 = act_from_p2 ? 3'd0 : 3'd3; // defender BB
    wire [2:0] def_g1 = act_from_p2 ? 3'd1 : 3'd4; // defender CR
    wire [2:0] def_g2 = act_from_p2 ? 3'd2 : 3'd5; // defender PB

    wire hit_s0_k0 = (fire_col == seg_c0[def_g0]) && (fire_row == seg_r0[def_g0]);
    wire hit_s0_k1 = (fire_col == seg_c1[def_g0]) && (fire_row == seg_r1[def_g0]);
    wire hit_s0_k2 = (fire_col == seg_c2[def_g0]) && (fire_row == seg_r2[def_g0]);

    wire hit_s1_k0 = (fire_col == seg_c0[def_g1]) && (fire_row == seg_r0[def_g1]);
    wire hit_s1_k1 = (fire_col == seg_c1[def_g1]) && (fire_row == seg_r1[def_g1]);

    wire hit_s2_k0 = (fire_col == seg_c0[def_g2]) && (fire_row == seg_r0[def_g2]);
    wire hit_s2_k1 = (fire_col == seg_c1[def_g2]) && (fire_row == seg_r1[def_g2]);

    reg        comb_fire_fresh_hit;
    reg [1:0]  comb_fire_idx;
    reg [2:0]  comb_fire_new_hm;
    reg [1:0]  comb_fire_new_hp;

    always @(*) begin
        comb_fire_fresh_hit = 1'b0;
        comb_fire_idx       = SHIP_BB;
        comb_fire_new_hm    = 3'b000;
        comb_fire_new_hp    = 2'd0;

        if (hit_s0_k0 && !shm[def_g0][0]) begin
            comb_fire_fresh_hit = 1'b1;
            comb_fire_idx       = SHIP_BB;
            comb_fire_new_hm    = shm[def_g0] | 3'b001;
            comb_fire_new_hp    = shp[def_g0] - 2'd1;
        end else if (hit_s0_k1 && !shm[def_g0][1]) begin
            comb_fire_fresh_hit = 1'b1;
            comb_fire_idx       = SHIP_BB;
            comb_fire_new_hm    = shm[def_g0] | 3'b010;
            comb_fire_new_hp    = shp[def_g0] - 2'd1;
        end else if (hit_s0_k2 && !shm[def_g0][2]) begin
            comb_fire_fresh_hit = 1'b1;
            comb_fire_idx       = SHIP_BB;
            comb_fire_new_hm    = shm[def_g0] | 3'b100;
            comb_fire_new_hp    = shp[def_g0] - 2'd1;
        end else if (hit_s1_k0 && !shm[def_g1][0]) begin
            comb_fire_fresh_hit = 1'b1;
            comb_fire_idx       = SHIP_CR;
            comb_fire_new_hm    = shm[def_g1] | 3'b001;
            comb_fire_new_hp    = shp[def_g1] - 2'd1;
        end else if (hit_s1_k1 && !shm[def_g1][1]) begin
            comb_fire_fresh_hit = 1'b1;
            comb_fire_idx       = SHIP_CR;
            comb_fire_new_hm    = shm[def_g1] | 3'b010;
            comb_fire_new_hp    = shp[def_g1] - 2'd1;
        end else if (hit_s2_k0 && !shm[def_g2][0]) begin
            comb_fire_fresh_hit = 1'b1;
            comb_fire_idx       = SHIP_PB;
            comb_fire_new_hm    = shm[def_g2] | 3'b001;
            comb_fire_new_hp    = shp[def_g2] - 2'd1;
        end else if (hit_s2_k1 && !shm[def_g2][1]) begin
            comb_fire_fresh_hit = 1'b1;
            comb_fire_idx       = SHIP_PB;
            comb_fire_new_hm    = shm[def_g2] | 3'b010;
            comb_fire_new_hp    = shp[def_g2] - 2'd1;
        end
    end

    // Helper: map 3-bit skill slot (1..4) to 2-bit last_skill banner ID (0..3)
    function [1:0] skill_to_last;
        input [2:0] sk;
        begin
            case (sk)
                SKILL_SHOVE:    skill_to_last = LAST_SHOVE;
                SKILL_FREEZE:   skill_to_last = LAST_FREEZE;
                SKILL_RECOVERY: skill_to_last = LAST_RECOVERY;
                SKILL_SONAR:    skill_to_last = LAST_SONAR;
                default:        skill_to_last = LAST_SHOVE;
            endcase
        end
    endfunction

    // Helper: check if both TX FIFOs have room
    wire tx_ready_both = !p1_tx_full && !p2_tx_full;
    wire [1:0] init_sidx   = step_cnt - 3'd1; // valid when step_cnt in 1..3
    wire [1:0] resync_eidx = step_cnt - 3'd3; // valid when step_cnt in 3..5

    // -------------------------------------------------------------------------
    // Main Master Control FSM
    // -------------------------------------------------------------------------
    reg        pick_p2;
    reg [7:0]  rx_op_sel;
    reg [39:0] rx_pay_sel;
    reg [2:0]  next_p1_hp, next_p2_hp;
    reg [3:0]  next_rounds;
    reg        next_rhalf;
    reg        game_over;
    reg [1:0]  next_win;
    reg [1:0]  next_turn;
    reg        next_frz_p1, next_frz_p2;
    reg [2:0]  cast_card;
    reg [2:0]  gidx_tmp;

    always @(posedge clk) begin
        if (!rst_n) begin
            fsm_st               <= ST_IDLE;
            step_cnt             <= 3'd0;
            rr_p2                <= 1'b0;
            pend_cast_en         <= 1'b0;
            pend_cast_slot       <= 1'b0;
            active_cast_slot     <= 1'b0;

            act_from_p2          <= 1'b0;
            plc_idx              <= 2'd0;
            plc_dir              <= 2'd0;
            plc_rdy              <= 1'b0;
            plc_col              <= 4'd0;
            plc_row              <= 3'd0;

            fire_col             <= 4'd0;
            fire_row             <= 3'd0;
            fire_res             <= SHOT_MISS;
            fire_hit_idx         <= 2'd0;
            fire_new_hp          <= 2'd0;
            fire_ended_game      <= 1'b0;

            send_skill_type      <= SKILL_EMPTY;
            send_p1_ship_en      <= 1'b0;
            send_p1_ship_idx     <= 2'd0;
            send_p2_ship_en      <= 1'b0;
            send_p2_ship_idx     <= 2'd0;

            p1_rx_pop            <= 1'b0;
            p2_rx_pop            <= 1'b0;
            p1_tx_push           <= 1'b0;
            p1_tx_op             <= 8'd0;
            p1_tx_pay            <= 40'd0;
            p2_tx_push           <= 1'b0;
            p2_tx_op             <= 8'd0;
            p2_tx_pay            <= 40'd0;

            clear_board          <= 1'b0;
            p1_ship_we           <= 1'b0;
            p1_ship_widx         <= 2'd0;
            p1_ship_wcol         <= 4'd0;
            p1_ship_wrow         <= 3'd0;
            p1_ship_wdir         <= 2'd0;
            p1_ship_whmask       <= 3'd0;

            p2_ship_we           <= 1'b0;
            p2_ship_widx         <= 2'd0;
            p2_ship_wcol         <= 4'd0;
            p2_ship_wrow         <= 3'd0;
            p2_ship_wdir         <= 2'd0;
            p2_ship_whmask       <= 3'd0;

            mark_we              <= 1'b0;
            mark_wcol            <= 4'd0;
            mark_wrow            <= 3'd0;
            mark_wval            <= 2'd0;

            ctrl_we              <= 1'b0;
            ctrl_screen_in       <= SCR_MENU;
            ctrl_turn_in         <= TURN_NONE;
            ctrl_winner_in       <= WIN_NONE;
            ctrl_round_lim_en_in <= 1'b1;
            ctrl_rounds_left_in  <= DEFAULT_ROUNDS;
            ctrl_round_half_in   <= 1'b0;
            ctrl_p1_ready_in     <= 1'b0;
            ctrl_p2_ready_in     <= 1'b0;
            ctrl_freeze_p1_in    <= 1'b0;
            ctrl_freeze_p2_in    <= 1'b0;

            skill_we             <= 1'b0;
            skill_slot0_in       <= SKILL_EMPTY;
            skill_slot1_in       <= SKILL_EMPTY;
            skill_charge_cnt_in  <= 1'b0;
            skill_last_in        <= LAST_SHOVE;
            skill_last_seq_in    <= 4'd0;

            sonar_we             <= 1'b0;
            sonar_ttl_in         <= 2'd0;
            sonar_p1_col_in      <= 4'd7;
            sonar_p1_row_in      <= 3'd0;
            sonar_p1_det_in      <= 1'b0;
            sonar_p2_col_in      <= 4'd0;
            sonar_p2_row_in      <= 3'd0;
            sonar_p2_det_in      <= 1'b0;

            skill_start          <= 1'b0;
            skill_type           <= SKILL_EMPTY;
        end else begin
            // Default all 1-cycle strobes low
            p1_rx_pop   <= 1'b0;
            p2_rx_pop   <= 1'b0;
            p1_tx_push  <= 1'b0;
            p2_tx_push  <= 1'b0;
            clear_board <= 1'b0;
            p1_ship_we  <= 1'b0;
            p2_ship_we  <= 1'b0;
            mark_we     <= 1'b0;
            ctrl_we     <= 1'b0;
            skill_we    <= 1'b0;
            sonar_we    <= 1'b0;
            skill_start <= 1'b0;

            // Latch Master skill cast keys anytime during BATTLE
            if (screen == SCR_BATTLE) begin
                if (key_slot0) begin
                    pend_cast_en   <= 1'b1;
                    pend_cast_slot <= 1'b0;
                end else if (key_slot1) begin
                    pend_cast_en   <= 1'b1;
                    pend_cast_slot <= 1'b1;
                end
            end else begin
                pend_cast_en <= 1'b0;
            end

            // Global soft-reset (Esc) from any screen when in ST_IDLE
            case (fsm_st)
                ST_IDLE: begin
                    if (key_esc) begin
                        clear_board          <= 1'b1;
                        ctrl_we              <= 1'b1;
                        ctrl_screen_in       <= SCR_MENU;
                        ctrl_turn_in         <= TURN_NONE;
                        ctrl_winner_in       <= WIN_NONE;
                        ctrl_round_lim_en_in <= round_limit_en;
                        ctrl_rounds_left_in  <= DEFAULT_ROUNDS;
                        ctrl_round_half_in   <= 1'b0;
                        ctrl_p1_ready_in     <= 1'b0;
                        ctrl_p2_ready_in     <= 1'b0;
                        ctrl_freeze_p1_in    <= 1'b0;
                        ctrl_freeze_p2_in    <= 1'b0;
                        pend_cast_en         <= 1'b0;
                        step_cnt             <= 3'd0;
                        fsm_st               <= ST_SYNC_BCAST;
                    end else if ((screen == SCR_MENU) && key_mode) begin
                        ctrl_we              <= 1'b1;
                        ctrl_screen_in       <= SCR_MENU;
                        ctrl_turn_in         <= TURN_NONE;
                        ctrl_winner_in       <= WIN_NONE;
                        ctrl_round_lim_en_in <= ~round_limit_en;
                        ctrl_rounds_left_in  <= (~round_limit_en) ? DEFAULT_ROUNDS : 4'd0;
                        ctrl_round_half_in   <= 1'b0;
                        ctrl_p1_ready_in     <= 1'b0;
                        ctrl_p2_ready_in     <= 1'b0;
                        ctrl_freeze_p1_in    <= 1'b0;
                        ctrl_freeze_p2_in    <= 1'b0;
                        step_cnt             <= 3'd0;
                        fsm_st               <= ST_SYNC_BCAST;
                    end else if ((screen == SCR_MENU) && key_start && link_ok_p1 && link_ok_p2) begin
                        clear_board          <= 1'b1;
                        ctrl_we              <= 1'b1;
                        ctrl_screen_in       <= SCR_PLACEMENT;
                        ctrl_turn_in         <= TURN_NONE;
                        ctrl_winner_in       <= WIN_NONE;
                        ctrl_round_lim_en_in <= round_limit_en;
                        ctrl_rounds_left_in  <= round_limit_en ? DEFAULT_ROUNDS : 4'd0;
                        ctrl_round_half_in   <= 1'b0;
                        ctrl_p1_ready_in     <= 1'b0;
                        ctrl_p2_ready_in     <= 1'b0;
                        ctrl_freeze_p1_in    <= 1'b0;
                        ctrl_freeze_p2_in    <= 1'b0;
                        step_cnt             <= 3'd0;
                        fsm_st               <= ST_INIT_PLACE;
                    end else if ((screen == SCR_VICTORY) && key_start) begin
                        clear_board          <= 1'b1;
                        ctrl_we              <= 1'b1;
                        ctrl_screen_in       <= SCR_MENU;
                        ctrl_turn_in         <= TURN_NONE;
                        ctrl_winner_in       <= WIN_NONE;
                        ctrl_round_lim_en_in <= round_limit_en;
                        ctrl_rounds_left_in  <= round_limit_en ? DEFAULT_ROUNDS : 4'd0;
                        ctrl_round_half_in   <= 1'b0;
                        ctrl_p1_ready_in     <= 1'b0;
                        ctrl_p2_ready_in     <= 1'b0;
                        ctrl_freeze_p1_in    <= 1'b0;
                        ctrl_freeze_p2_in    <= 1'b0;
                        step_cnt             <= 3'd0;
                        fsm_st               <= ST_SYNC_BCAST;
                    end else if (p1_rx_valid || p2_rx_valid) begin
                        // Round-robin select between P1 and P2 RX FIFOs
                        if (p1_rx_valid && p2_rx_valid)
                            pick_p2 = rr_p2;
                        else
                            pick_p2 = p2_rx_valid;

                        rr_p2       <= ~pick_p2;
                        act_from_p2 <= pick_p2;

                        if (pick_p2) begin
                            p2_rx_pop  <= 1'b1;
                            rx_op_sel  = p2_rx_op;
                            rx_pay_sel = p2_rx_pay;
                        end else begin
                            p1_rx_pop  <= 1'b1;
                            rx_op_sel  = p1_rx_op;
                            rx_pay_sel = p1_rx_pay;
                        end

                        case (rx_op_sel)
                            OP_RESYNC_REQ: begin
                                step_cnt <= 3'd0;
                                fsm_st   <= ST_RESYNC_BURST;
                            end

                            OP_PLACE_UPD: begin
                                if (screen == SCR_PLACEMENT) begin
                                    plc_idx <= `PLACE_SHIP_IDX(rx_pay_sel);
                                    plc_dir <= `PLACE_DIR(rx_pay_sel);
                                    plc_rdy <= `PLACE_READY(rx_pay_sel);
                                    plc_col <= `PLACE_COL(rx_pay_sel);
                                    plc_row <= `PLACE_ROW(rx_pay_sel);
                                    fsm_st  <= ST_PLACE_CHECK;
                                end
                            end

                            OP_ACT_FIRE: begin
                                if (screen == SCR_BATTLE) begin
                                    if ((!pick_p2 && (turn == TURN_P1) && (`FIRE_COL(rx_pay_sel) >= P2_COL_MIN) && (`FIRE_COL(rx_pay_sel) <= P2_COL_MAX)) ||
                                        ( pick_p2 && (turn == TURN_P2) && (`FIRE_COL(rx_pay_sel) <= P1_COL_MAX))) begin
                                        fire_col <= `FIRE_COL(rx_pay_sel);
                                        fire_row <= `FIRE_ROW(rx_pay_sel);
                                        fsm_st   <= ST_FIRE_RESOLVE;
                                    end
                                end
                            end

                            default: ;
                        endcase
                    end else if ((screen == SCR_BATTLE) && pend_cast_en) begin
                        cast_card = pend_cast_slot ? slot1 : slot0;
                        pend_cast_en <= 1'b0;

                        // Do not consume card if slot empty or Freeze already active
                        if ((cast_card >= SKILL_SHOVE) && (cast_card <= SKILL_SONAR) &&
                            !((cast_card == SKILL_FREEZE) && (freeze_p1 || freeze_p2))) begin
                            active_cast_slot <= pend_cast_slot;
                            skill_start      <= 1'b1;
                            skill_type       <= cast_card;
                            fsm_st           <= ST_SKILL_WAIT;
                        end
                    end
                end

                // Wait 1 cycle for master_state commit, then push fresh SYNC_STATE to both links
                ST_SYNC_BCAST: begin
                    if (step_cnt == 3'd0) begin
                        step_cnt <= 3'd1;
                    end else if (tx_ready_both) begin
                        p1_tx_push <= 1'b1;
                        p1_tx_op   <= OP_SYNC_STATE;
                        p1_tx_pay  <= sync_state_pay;
                        p2_tx_push <= 1'b1;
                        p2_tx_op   <= OP_SYNC_STATE;
                        p2_tx_pay  <= sync_state_pay;
                        fsm_st     <= ST_IDLE;
                    end
                end

                // Wait 1 cycle for clear_board commit, then send 3 default own ships + SYNC_STATE
                ST_INIT_PLACE: begin
                    if (step_cnt == 3'd0) begin
                        step_cnt <= 3'd1;
                    end else if (tx_ready_both) begin
                        if (step_cnt <= 3'd3) begin
                            p1_tx_push <= 1'b1;
                            p1_tx_op   <= OP_SHIP_SYNC;
                            p1_tx_pay  <= `PACK_SHIP_SYNC(init_sidx, 1'b0, sdir[init_sidx], shm[init_sidx], ships_alive[init_sidx], sc[init_sidx], sr[init_sidx]);

                            p2_tx_push <= 1'b1;
                            p2_tx_op   <= OP_SHIP_SYNC;
                            p2_tx_pay  <= `PACK_SHIP_SYNC(init_sidx, 1'b0, sdir[init_sidx + 3'd3], shm[init_sidx + 3'd3], ships_alive[init_sidx + 3'd3], sc[init_sidx + 3'd3], sr[init_sidx + 3'd3]);

                            step_cnt   <= step_cnt + 3'd1;
                        end else begin
                            p1_tx_push <= 1'b1;
                            p1_tx_op   <= OP_SYNC_STATE;
                            p1_tx_pay  <= sync_state_pay;
                            p2_tx_push <= 1'b1;
                            p2_tx_op   <= OP_SYNC_STATE;
                            p2_tx_pay  <= sync_state_pay;
                            fsm_st     <= ST_IDLE;
                        end
                    end
                end

                // Validate and commit PLACE_UPD
                ST_PLACE_CHECK: begin
                    if (plc_valid) begin
                        if (!act_from_p2) begin
                            p1_ship_we     <= 1'b1;
                            p1_ship_widx   <= plc_idx;
                            p1_ship_wcol   <= plc_col;
                            p1_ship_wrow   <= plc_row;
                            p1_ship_wdir   <= plc_dir;
                            p1_ship_whmask <= 3'b000;
                        end else begin
                            p2_ship_we     <= 1'b1;
                            p2_ship_widx   <= plc_idx;
                            p2_ship_wcol   <= plc_col;
                            p2_ship_wrow   <= plc_row;
                            p2_ship_wdir   <= plc_dir;
                            p2_ship_whmask <= 3'b000;
                        end

                        ctrl_we              <= 1'b1;
                        ctrl_round_lim_en_in <= round_limit_en;
                        ctrl_rounds_left_in  <= round_limit_en ? DEFAULT_ROUNDS : 4'd0;
                        ctrl_round_half_in   <= 1'b0;
                        ctrl_winner_in       <= WIN_NONE;
                        ctrl_freeze_p1_in    <= 1'b0;
                        ctrl_freeze_p2_in    <= 1'b0;

                        if ((!act_from_p2 && plc_rdy && p2_ready) ||
                            ( act_from_p2 && plc_rdy && p1_ready)) begin
                            // Both ready -> lock boards and start BATTLE
                            ctrl_screen_in   <= SCR_BATTLE;
                            ctrl_turn_in     <= TURN_P1;
                            ctrl_p1_ready_in <= 1'b1;
                            ctrl_p2_ready_in <= 1'b1;
                        end else begin
                            ctrl_screen_in   <= SCR_PLACEMENT;
                            ctrl_turn_in     <= TURN_NONE;
                            ctrl_p1_ready_in <= act_from_p2 ? p1_ready : plc_rdy;
                            ctrl_p2_ready_in <= act_from_p2 ? plc_rdy  : p2_ready;
                        end
                        step_cnt <= 3'd0;
                        fsm_st   <= ST_SYNC_BCAST;
                    end else begin
                        // Invalid placement: ignore cleanly
                        fsm_st <= ST_IDLE;
                    end
                end

                // Authoritative ACT_FIRE resolution (damage, marks, sonar TTL, card draw, freeze, victory)
                ST_FIRE_RESOLVE: begin
                    // 1. Update defender ship & shot marker
                    mark_we   <= 1'b1;
                    mark_wcol <= fire_col;
                    mark_wrow <= fire_row;

                    if (comb_fire_fresh_hit) begin
                        mark_wval    <= MARK_HIT;
                        fire_res     <= (comb_fire_new_hp == 2'd0) ? SHOT_SUNK : SHOT_HIT;
                        fire_hit_idx <= comb_fire_idx;
                        fire_new_hp  <= comb_fire_new_hp;

                        if (act_from_p2) begin
                            // P2 shot P1
                            p1_ship_we     <= 1'b1;
                            p1_ship_widx   <= comb_fire_idx;
                            p1_ship_wcol   <= sc[comb_fire_idx];
                            p1_ship_wrow   <= sr[comb_fire_idx];
                            p1_ship_wdir   <= sdir[comb_fire_idx];
                            p1_ship_whmask <= comb_fire_new_hm;
                        end else begin
                            // P1 shot P2
                            p2_ship_we     <= 1'b1;
                            p2_ship_widx   <= comb_fire_idx;
                            p2_ship_wcol   <= sc[comb_fire_idx + 3'd3];
                            p2_ship_wrow   <= sr[comb_fire_idx + 3'd3];
                            p2_ship_wdir   <= sdir[comb_fire_idx + 3'd3];
                            p2_ship_whmask <= comb_fire_new_hm;
                        end
                    end else begin
                        mark_wval    <= MARK_MISS;
                        fire_res     <= SHOT_MISS;
                        fire_hit_idx <= 2'd0;
                        fire_new_hp  <= 2'd0;
                    end

                    // 2. Compute post-shot HP & rounds
                    next_p1_hp = (act_from_p2  && comb_fire_fresh_hit) ? (p1_hp - 3'd1) : p1_hp;
                    next_p2_hp = (!act_from_p2 && comb_fire_fresh_hit) ? (p2_hp - 3'd1) : p2_hp;

                    next_rhalf  = ~round_half;
                    next_rounds = (round_limit_en && round_half && (rounds_left > 4'd0))
                                  ? (rounds_left - 4'd1) : rounds_left;

                    // 3. Decrement Sonar TTL on every resolved move
                    if (sonar_ttl > 2'd0) begin
                        sonar_we        <= 1'b1;
                        sonar_ttl_in    <= sonar_ttl - 2'd1;
                        sonar_p1_col_in <= sonar_p1_col;
                        sonar_p1_row_in <= sonar_p1_row;
                        sonar_p1_det_in <= sonar_p1_det;
                        sonar_p2_col_in <= sonar_p2_col;
                        sonar_p2_row_in <= sonar_p2_row;
                        sonar_p2_det_in <= sonar_p2_det;
                    end

                    // 4. Victory check
                    game_over = 1'b0;
                    next_win  = WIN_NONE;
                    if (next_p1_hp == 3'd0) begin
                        game_over = 1'b1;
                        next_win  = WIN_P2;
                    end else if (next_p2_hp == 3'd0) begin
                        game_over = 1'b1;
                        next_win  = WIN_P1;
                    end else if (round_limit_en && (next_rounds == 4'd0)) begin
                        game_over = 1'b1;
                        if (next_p1_hp > next_p2_hp)      next_win = WIN_P1;
                        else if (next_p2_hp > next_p1_hp) next_win = WIN_P2;
                        else                              next_win = WIN_DRAW;
                    end

                    // 5. Turn switch + Freeze skip
                    next_frz_p1 = freeze_p1;
                    next_frz_p2 = freeze_p2;
                    if (game_over) begin
                        next_turn = TURN_NONE;
                    end else if (!act_from_p2) begin
                        // P1 just fired -> normally P2's turn
                        if (freeze_p2) begin
                            next_frz_p2 = 1'b0;
                            next_turn   = TURN_P1; // P2 skipped -> P1 fires again
                        end else begin
                            next_turn   = TURN_P2;
                        end
                    end else begin
                        // P2 just fired -> normally P1's turn
                        if (freeze_p1) begin
                            next_frz_p1 = 1'b0;
                            next_turn   = TURN_P2; // P1 skipped -> P2 fires again
                        end else begin
                            next_turn   = TURN_P1;
                        end
                    end

                    ctrl_we              <= 1'b1;
                    ctrl_screen_in       <= game_over ? SCR_VICTORY : SCR_BATTLE;
                    ctrl_turn_in         <= next_turn;
                    ctrl_winner_in       <= next_win;
                    ctrl_round_lim_en_in <= round_limit_en;
                    ctrl_rounds_left_in  <= next_rounds;
                    ctrl_round_half_in   <= next_rhalf;
                    ctrl_p1_ready_in     <= p1_ready;
                    ctrl_p2_ready_in     <= p2_ready;
                    ctrl_freeze_p1_in    <= next_frz_p1;
                    ctrl_freeze_p2_in    <= next_frz_p2;

                    // 6. Master 2-slot random card charging (only when >=1 slot empty & match continues)
                    if (!game_over) begin
                        skill_we          <= 1'b1;
                        skill_last_in     <= last_skill;
                        skill_last_seq_in <= last_skill_seq;

                        if ((slot0 == SKILL_EMPTY) || (slot1 == SKILL_EMPTY)) begin
                            if (charge_move_cnt == 1'b1) begin
                                // 2nd move -> draw 1 random card into first empty slot
                                skill_charge_cnt_in <= 1'b0;
                                if (slot0 == SKILL_EMPTY) begin
                                    skill_slot0_in <= rand_card;
                                    skill_slot1_in <= slot1;
                                end else begin
                                    skill_slot0_in <= slot0;
                                    skill_slot1_in <= rand_card;
                                end
                            end else begin
                                skill_charge_cnt_in <= 1'b1;
                                skill_slot0_in      <= slot0;
                                skill_slot1_in      <= slot1;
                            end
                        end else begin
                            // Both slots full -> pause charging at 0
                            skill_charge_cnt_in <= 1'b0;
                            skill_slot0_in      <= slot0;
                            skill_slot1_in      <= slot1;
                        end
                    end

                    fire_ended_game <= game_over;
                    step_cnt        <= 3'd0;
                    fsm_st          <= ST_FIRE_SEND;
                end

                // Enqueue SHOT_RES -> SHIP_SYNC (victim, plus attacker if sunk) -> SYNC_STATE / VICTORY reveal
                ST_FIRE_SEND: begin
                    if (tx_ready_both) begin
                        if (step_cnt == 3'd0) begin
                            // Step 0: broadcast SHOT_RES to both players
                            p1_tx_push <= 1'b1;
                            p1_tx_op   <= OP_SHOT_RES;
                            p1_tx_pay  <= `PACK_SHOT_RES(act_from_p2, fire_col, fire_row, fire_res, fire_hit_idx, fire_new_hp);

                            p2_tx_push <= 1'b1;
                            p2_tx_op   <= OP_SHOT_RES;
                            p2_tx_pay  <= `PACK_SHOT_RES(act_from_p2, fire_col, fire_row, fire_res, fire_hit_idx, fire_new_hp);

                            step_cnt   <= 3'd1;
                        end else if (step_cnt == 3'd1) begin
                            // Step 1: if HIT or SUNK, send updated SHIP_SYNC to victim; if SUNK, also reveal to attacker
                            if (fire_res != SHOT_MISS) begin
                                gidx_tmp = act_from_p2 ? {1'b0, fire_hit_idx} : ({1'b0, fire_hit_idx} + 3'd3);

                                if (act_from_p2) begin
                                    // P1 is victim -> own ship update
                                    p1_tx_push <= 1'b1;
                                    p1_tx_op   <= OP_SHIP_SYNC;
                                    p1_tx_pay  <= `PACK_SHIP_SYNC(fire_hit_idx, 1'b0, sdir[gidx_tmp], shm[gidx_tmp], ships_alive[gidx_tmp], sc[gidx_tmp], sr[gidx_tmp]);

                                    // P2 is attacker -> only reveal if SUNK
                                    if (fire_res == SHOT_SUNK) begin
                                        p2_tx_push <= 1'b1;
                                        p2_tx_op   <= OP_SHIP_SYNC;
                                        p2_tx_pay  <= `PACK_SHIP_SYNC(fire_hit_idx, 1'b1, sdir[gidx_tmp], shm[gidx_tmp], 1'b0, sc[gidx_tmp], sr[gidx_tmp]);
                                    end
                                end else begin
                                    // P2 is victim -> own ship update
                                    p2_tx_push <= 1'b1;
                                    p2_tx_op   <= OP_SHIP_SYNC;
                                    p2_tx_pay  <= `PACK_SHIP_SYNC(fire_hit_idx, 1'b0, sdir[gidx_tmp], shm[gidx_tmp], ships_alive[gidx_tmp], sc[gidx_tmp], sr[gidx_tmp]);

                                    // P1 is attacker -> only reveal if SUNK
                                    if (fire_res == SHOT_SUNK) begin
                                        p1_tx_push <= 1'b1;
                                        p1_tx_op   <= OP_SHIP_SYNC;
                                        p1_tx_pay  <= `PACK_SHIP_SYNC(fire_hit_idx, 1'b1, sdir[gidx_tmp], shm[gidx_tmp], 1'b0, sc[gidx_tmp], sr[gidx_tmp]);
                                    end
                                end
                            end

                            if (fire_ended_game) begin
                                step_cnt <= 3'd0;
                                fsm_st   <= ST_VICTORY_REV;
                            end else begin
                                step_cnt <= 3'd2;
                            end
                        end else begin
                            // Step 2: broadcast updated SYNC_STATE
                            p1_tx_push <= 1'b1;
                            p1_tx_op   <= OP_SYNC_STATE;
                            p1_tx_pay  <= sync_state_pay;
                            p2_tx_push <= 1'b1;
                            p2_tx_op   <= OP_SYNC_STATE;
                            p2_tx_pay  <= sync_state_pay;
                            fsm_st     <= ST_IDLE;
                        end
                    end
                end

                // Wait for master_skills to finish and commit results to master_state
                ST_SKILL_WAIT: begin
                    if (skill_done) begin
                        // Consume cast slot and bump last_skill_seq
                        skill_we            <= 1'b1;
                        skill_slot0_in      <= active_cast_slot ? slot0 : SKILL_EMPTY;
                        skill_slot1_in      <= active_cast_slot ? SKILL_EMPTY : slot1;
                        skill_charge_cnt_in <= charge_move_cnt;
                        skill_last_in       <= skill_to_last(skill_done_type);
                        skill_last_seq_in   <= last_skill_seq + 4'd1;

                        send_skill_type     <= skill_done_type;
                        send_p1_ship_en     <= 1'b0;
                        send_p2_ship_en     <= 1'b0;

                        case (skill_done_type)
                            SKILL_SHOVE: begin
                                if (p1_shove_ok) begin
                                    p1_ship_we       <= 1'b1;
                                    p1_ship_widx     <= p1_shove_idx;
                                    p1_ship_wcol     <= p1_shove_col;
                                    p1_ship_wrow     <= p1_shove_row;
                                    p1_ship_wdir     <= p1_shove_dir;
                                    p1_ship_whmask   <= p1_shove_hmask;
                                    send_p1_ship_en  <= 1'b1;
                                    send_p1_ship_idx <= p1_shove_idx;
                                end
                                if (p2_shove_ok) begin
                                    p2_ship_we       <= 1'b1;
                                    p2_ship_widx     <= p2_shove_idx;
                                    p2_ship_wcol     <= p2_shove_col;
                                    p2_ship_wrow     <= p2_shove_row;
                                    p2_ship_wdir     <= p2_shove_dir;
                                    p2_ship_whmask   <= p2_shove_hmask;
                                    send_p2_ship_en  <= 1'b1;
                                    send_p2_ship_idx <= p2_shove_idx;
                                end
                            end

                            SKILL_FREEZE: begin
                                ctrl_we              <= 1'b1;
                                ctrl_screen_in       <= screen;
                                ctrl_turn_in         <= turn;
                                ctrl_winner_in       <= winner;
                                ctrl_round_lim_en_in <= round_limit_en;
                                ctrl_rounds_left_in  <= rounds_left;
                                ctrl_round_half_in   <= round_half;
                                ctrl_p1_ready_in     <= p1_ready;
                                ctrl_p2_ready_in     <= p2_ready;
                                ctrl_freeze_p1_in    <= frz_target_p2 ? freeze_p1 : 1'b1;
                                ctrl_freeze_p2_in    <= frz_target_p2 ? 1'b1 : freeze_p2;
                            end

                            SKILL_RECOVERY: begin
                                if (p1_rec_ok) begin
                                    p1_ship_we       <= 1'b1;
                                    p1_ship_widx     <= p1_rec_idx;
                                    p1_ship_wcol     <= p1_rec_col;
                                    p1_ship_wrow     <= p1_rec_row;
                                    p1_ship_wdir     <= p1_rec_dir;
                                    p1_ship_whmask   <= p1_rec_new_hmask;
                                    send_p1_ship_en  <= 1'b1;
                                    send_p1_ship_idx <= p1_rec_idx;
                                end
                                if (p2_rec_ok) begin
                                    p2_ship_we       <= 1'b1;
                                    p2_ship_widx     <= p2_rec_idx;
                                    p2_ship_wcol     <= p2_rec_col;
                                    p2_ship_wrow     <= p2_rec_row;
                                    p2_ship_wdir     <= p2_rec_dir;
                                    p2_ship_whmask   <= p2_rec_new_hmask;
                                    send_p2_ship_en  <= 1'b1;
                                    send_p2_ship_idx <= p2_rec_idx;
                                end
                            end

                            SKILL_SONAR: begin
                                sonar_we        <= 1'b1;
                                sonar_ttl_in    <= SONAR_TTL_INIT; // 2 moves (1 round)
                                sonar_p1_col_in <= snr_p1_col;
                                sonar_p1_row_in <= snr_p1_row;
                                sonar_p1_det_in <= snr_p1_det;
                                sonar_p2_col_in <= snr_p2_col;
                                sonar_p2_row_in <= snr_p2_row;
                                sonar_p2_det_in <= snr_p2_det;
                            end

                            default: ;
                        endcase

                        step_cnt <= 3'd0;
                        fsm_st   <= ST_SKILL_SEND;
                    end
                end

                // Wait 1 cycle for master_state commit, then push private skill packets + SYNC_STATE
                ST_SKILL_SEND: begin
                    if (step_cnt == 3'd0) begin
                        step_cnt <= 3'd1;
                    end else if (tx_ready_both) begin
                        if (step_cnt == 3'd1) begin
                            if ((send_skill_type == SKILL_SHOVE) || (send_skill_type == SKILL_RECOVERY)) begin
                                // Fog-of-war: send updated ship ONLY to its own owner (is_enemy=0)
                                if (send_p1_ship_en) begin
                                    p1_tx_push <= 1'b1;
                                    p1_tx_op   <= OP_SHIP_SYNC;
                                    p1_tx_pay  <= `PACK_SHIP_SYNC(send_p1_ship_idx, 1'b0, sdir[send_p1_ship_idx], shm[send_p1_ship_idx], ships_alive[send_p1_ship_idx], sc[send_p1_ship_idx], sr[send_p1_ship_idx]);
                                end
                                if (send_p2_ship_en) begin
                                    p2_tx_push <= 1'b1;
                                    p2_tx_op   <= OP_SHIP_SYNC;
                                    p2_tx_pay  <= `PACK_SHIP_SYNC(send_p2_ship_idx, 1'b0, sdir[send_p2_ship_idx + 3'd3], shm[send_p2_ship_idx + 3'd3], ships_alive[send_p2_ship_idx + 3'd3], sc[send_p2_ship_idx + 3'd3], sr[send_p2_ship_idx + 3'd3]);
                                end
                            end else if (send_skill_type == SKILL_SONAR) begin
                                p1_tx_push <= 1'b1;
                                p1_tx_op   <= OP_SONAR_SYNC;
                                p1_tx_pay  <= `PACK_SONAR_SYNC(1'b1, sonar_p1_col, sonar_p1_row, sonar_p1_det);

                                p2_tx_push <= 1'b1;
                                p2_tx_op   <= OP_SONAR_SYNC;
                                p2_tx_pay  <= `PACK_SONAR_SYNC(1'b1, sonar_p2_col, sonar_p2_row, sonar_p2_det);
                            end
                            step_cnt <= 3'd2;
                        end else begin
                            p1_tx_push <= 1'b1;
                            p1_tx_op   <= OP_SYNC_STATE;
                            p1_tx_pay  <= sync_state_pay;
                            p2_tx_push <= 1'b1;
                            p2_tx_op   <= OP_SYNC_STATE;
                            p2_tx_pay  <= sync_state_pay;
                            fsm_st     <= ST_IDLE;
                        end
                    end
                end

                // Reveal all 3 enemy ships to both players on VICTORY, then push SYNC_STATE
                ST_VICTORY_REV: begin
                    if (tx_ready_both) begin
                        if (step_cnt < 3'd3) begin
                            p1_tx_push <= 1'b1;
                            p1_tx_op   <= OP_SHIP_SYNC;
                            p1_tx_pay  <= `PACK_SHIP_SYNC(step_cnt[1:0], 1'b1, sdir[step_cnt + 3'd3], shm[step_cnt + 3'd3], ships_alive[step_cnt + 3'd3], sc[step_cnt + 3'd3], sr[step_cnt + 3'd3]);

                            p2_tx_push <= 1'b1;
                            p2_tx_op   <= OP_SHIP_SYNC;
                            p2_tx_pay  <= `PACK_SHIP_SYNC(step_cnt[1:0], 1'b1, sdir[step_cnt], shm[step_cnt], ships_alive[step_cnt], sc[step_cnt], sr[step_cnt]);

                            step_cnt   <= step_cnt + 3'd1;
                        end else begin
                            p1_tx_push <= 1'b1;
                            p1_tx_op   <= OP_SYNC_STATE;
                            p1_tx_pay  <= sync_state_pay;
                            p2_tx_push <= 1'b1;
                            p2_tx_op   <= OP_SYNC_STATE;
                            p2_tx_pay  <= sync_state_pay;
                            fsm_st     <= ST_IDLE;
                        end
                    end
                end

                // Reply to RESYNC_REQ on the requesting link only (respecting fog-of-war!)
                ST_RESYNC_BURST: begin
                    if ((!act_from_p2 && !p1_tx_full) || (act_from_p2 && !p2_tx_full)) begin
                        if (step_cnt < 3'd3) begin
                            // Own 3 ships (is_enemy=0)
                            gidx_tmp = act_from_p2 ? (step_cnt + 3'd3) : step_cnt;
                            if (!act_from_p2) begin
                                p1_tx_push <= 1'b1;
                                p1_tx_op   <= OP_SHIP_SYNC;
                                p1_tx_pay  <= `PACK_SHIP_SYNC(step_cnt[1:0], 1'b0, sdir[gidx_tmp], shm[gidx_tmp], ships_alive[gidx_tmp], sc[gidx_tmp], sr[gidx_tmp]);
                            end else begin
                                p2_tx_push <= 1'b1;
                                p2_tx_op   <= OP_SHIP_SYNC;
                                p2_tx_pay  <= `PACK_SHIP_SYNC(step_cnt[1:0], 1'b0, sdir[gidx_tmp], shm[gidx_tmp], ships_alive[gidx_tmp], sc[gidx_tmp], sr[gidx_tmp]);
                            end
                            step_cnt <= step_cnt + 3'd1;
                        end else if (step_cnt < 3'd6) begin
                            // Enemy ships: ONLY if sunk (!alive) or VICTORY
                            gidx_tmp = act_from_p2 ? (step_cnt - 3'd3) : step_cnt;
                            if (!ships_alive[gidx_tmp] || (screen == SCR_VICTORY)) begin
                                if (!act_from_p2) begin
                                    p1_tx_push <= 1'b1;
                                    p1_tx_op   <= OP_SHIP_SYNC;
                                    p1_tx_pay  <= `PACK_SHIP_SYNC(resync_eidx, 1'b1, sdir[gidx_tmp], shm[gidx_tmp], ships_alive[gidx_tmp], sc[gidx_tmp], sr[gidx_tmp]);
                                end else begin
                                    p2_tx_push <= 1'b1;
                                    p2_tx_op   <= OP_SHIP_SYNC;
                                    p2_tx_pay  <= `PACK_SHIP_SYNC(resync_eidx, 1'b1, sdir[gidx_tmp], shm[gidx_tmp], ships_alive[gidx_tmp], sc[gidx_tmp], sr[gidx_tmp]);
                                end
                            end
                            step_cnt <= step_cnt + 3'd1;
                        end else if (step_cnt == 3'd6) begin
                            // Active Sonar box (if any)
                            if (sonar_ttl > 2'd0) begin
                                if (!act_from_p2) begin
                                    p1_tx_push <= 1'b1;
                                    p1_tx_op   <= OP_SONAR_SYNC;
                                    p1_tx_pay  <= `PACK_SONAR_SYNC(1'b1, sonar_p1_col, sonar_p1_row, sonar_p1_det);
                                end else begin
                                    p2_tx_push <= 1'b1;
                                    p2_tx_op   <= OP_SONAR_SYNC;
                                    p2_tx_pay  <= `PACK_SONAR_SYNC(1'b1, sonar_p2_col, sonar_p2_row, sonar_p2_det);
                                end
                            end
                            step_cnt <= 3'd7;
                        end else begin
                            // Final SYNC_STATE
                            if (!act_from_p2) begin
                                p1_tx_push <= 1'b1;
                                p1_tx_op   <= OP_SYNC_STATE;
                                p1_tx_pay  <= sync_state_pay;
                            end else begin
                                p2_tx_push <= 1'b1;
                                p2_tx_op   <= OP_SYNC_STATE;
                                p2_tx_pay  <= sync_state_pay;
                            end
                            fsm_st <= ST_IDLE;
                        end
                    end
                end

                default: begin
                    fsm_st <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
