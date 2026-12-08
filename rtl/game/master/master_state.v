`timescale 1ns / 1ps

// module: master_state
// purpose: authoritative register store for Master (Board 3).
//          holds all 6 ships (col, row, dir, hit_mask), 14x8 shot marker grid,
//          match/turn/freeze/round state, 2 skill card slots, and sonar state.
//          derives per-ship HP, alive flags, fleet HP totals, and expanded ship
//          segment coordinates combinationally so state can never drift.

module master_state (
    input  wire         clk,
    input  wire         rst_n,

    // Clear board & match registers (entering PLACEMENT or returning to MENU)
    input  wire         clear_board,

    // Ship update ports (supports updating P1 and P2 simultaneously, e.g. Shove/Recovery)
    input  wire         p1_ship_we,
    input  wire [1:0]   p1_ship_widx,
    input  wire [3:0]   p1_ship_wcol,
    input  wire [2:0]   p1_ship_wrow,
    input  wire [1:0]   p1_ship_wdir,
    input  wire [2:0]   p1_ship_whmask,

    input  wire         p2_ship_we,
    input  wire [1:0]   p2_ship_widx,
    input  wire [3:0]   p2_ship_wcol,
    input  wire [2:0]   p2_ship_wrow,
    input  wire [1:0]   p2_ship_wdir,
    input  wire [2:0]   p2_ship_whmask,

    // Shot marker write port (14x8 grid, 2 bits per tile)
    input  wire         mark_we,
    input  wire [3:0]   mark_wcol,
    input  wire [2:0]   mark_wrow,
    input  wire [1:0]   mark_wval,

    // Match & turn state write ports
    input  wire         ctrl_we,
    input  wire [1:0]   ctrl_screen_in,
    input  wire [1:0]   ctrl_turn_in,
    input  wire [1:0]   ctrl_winner_in,
    input  wire         ctrl_round_lim_en_in,
    input  wire [3:0]   ctrl_rounds_left_in,
    input  wire         ctrl_round_half_in,
    input  wire         ctrl_p1_ready_in,
    input  wire         ctrl_p2_ready_in,
    input  wire         ctrl_freeze_p1_in,
    input  wire         ctrl_freeze_p2_in,

    // Skill card & last-event write ports
    input  wire         skill_we,
    input  wire [2:0]   skill_slot0_in,
    input  wire [2:0]   skill_slot1_in,
    input  wire         skill_charge_cnt_in,
    input  wire [1:0]   skill_last_in,
    input  wire [3:0]   skill_last_seq_in,

    // Sonar write port
    input  wire         sonar_we,
    input  wire [1:0]   sonar_ttl_in,
    input  wire [3:0]   sonar_p1_col_in,
    input  wire [2:0]   sonar_p1_row_in,
    input  wire         sonar_p1_det_in,
    input  wire [3:0]   sonar_p2_col_in,
    input  wire [2:0]   sonar_p2_row_in,
    input  wire         sonar_p2_det_in,

    // Read-only state outputs (packed flat for FSM, skills, bridge & VGA)
    // Ship packed layout per ship (12 bits): {col[3:0], row[2:0], dir[1:0], hit_mask[2:0]}
    // Indices 0..2 = P1 (BB,CR,PB), 3..5 = P2 (BB,CR,PB)
    output wire [71:0]  ships_flat,
    output wire [5:0]   ships_alive,   // [2:0]=P1, [5:3]=P2
    output wire [11:0]  ships_hp_flat, // 2 bits per ship: [1:0]=P1_BB .. [11:10]=P2_PB
    output wire [2:0]   p1_hp,
    output wire [2:0]   p2_hp,

    // Expanded ship segment coords (for overlap/hit/sonar checks without duplicating ship_geom)
    // Per ship: c0[3:0], r0[2:0], c1[3:0], r1[2:0], c2[3:0], r2[2:0] = 21 bits
    output wire [125:0] ships_seg_flat,

    output reg  [223:0] shot_marks,    // 112 tiles x 2 bits, idx = (row*14 + col)*2

    output reg  [1:0]   screen,
    output reg  [1:0]   turn,
    output reg  [1:0]   winner,
    output reg          round_limit_en,
    output reg  [3:0]   rounds_left,
    output reg          round_half,
    output reg          p1_ready,
    output reg          p2_ready,
    output reg          freeze_p1,
    output reg          freeze_p2,

    output reg  [2:0]   slot0,
    output reg  [2:0]   slot1,
    output reg          charge_move_cnt,
    output reg  [1:0]   last_skill,
    output reg  [3:0]   last_skill_seq,

    output reg  [1:0]   sonar_ttl,
    output reg  [3:0]   sonar_p1_col,
    output reg  [2:0]   sonar_p1_row,
    output reg          sonar_p1_det,
    output reg  [3:0]   sonar_p2_col,
    output reg  [2:0]   sonar_p2_row,
    output reg          sonar_p2_det,

    // Ready-to-send 40-bit SYNC_STATE payload
    output wire [39:0]  sync_state_pay
);

    `include "game_defs.vh"

    // 6 ship registers: 0..2 = P1 (BB,CR,PB), 3..5 = P2 (BB,CR,PB)
    reg [3:0] s_col   [0:5];
    reg [2:0] s_row   [0:5];
    reg [1:0] s_dir   [0:5];
    reg [2:0] s_hmask [0:5];

    wire [3:0] seg_c0 [0:5];
    wire [2:0] seg_r0 [0:5];
    wire [3:0] seg_c1 [0:5];
    wire [2:0] seg_r1 [0:5];
    wire [3:0] seg_c2 [0:5];
    wire [2:0] seg_r2 [0:5];
    wire [1:0] s_hp   [0:5];

    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_ships
            localparam [0:0] G_P2  = (g >= 3) ? 1'b1 : 1'b0;
            localparam [1:0] G_IDX = (g >= 3) ? (g - 3) : g;

            wire [1:0] unused_len;
            wire       unused_s2;
            wire       unused_ib;
            wire       unused_qh;
            wire [1:0] unused_qs;

            ship_geom u_geom (
                .owner_p2  (G_P2),
                .ship_idx  (G_IDX),
                .bow_col   (s_col[g]),
                .bow_row   (s_row[g]),
                .dir       (s_dir[g]),
                .qry_col   (4'd0),
                .qry_row   (3'd0),
                .ship_len  (unused_len),
                .seg2_en   (unused_s2),
                .c0        (seg_c0[g]),
                .r0        (seg_r0[g]),
                .c1        (seg_c1[g]),
                .r1        (seg_r1[g]),
                .c2        (seg_c2[g]),
                .r2        (seg_r2[g]),
                .in_bounds (unused_ib),
                .qry_hit   (unused_qh),
                .qry_seg   (unused_qs)
            );

            // Compute HP directly from hit_mask so HP can never drift
            if (G_IDX == SHIP_BB) begin : gen_bb_hp
                assign s_hp[g] = 2'd3 - ({1'b0, s_hmask[g][0]} + {1'b0, s_hmask[g][1]} + {1'b0, s_hmask[g][2]});
            end else begin : gen_2_hp
                assign s_hp[g] = 2'd2 - ({1'b0, s_hmask[g][0]} + {1'b0, s_hmask[g][1]});
            end

            assign ships_alive[g]               = (s_hp[g] != 2'd0);
            assign ships_hp_flat[g*2 +: 2]      = s_hp[g];
            assign ships_flat[g*12 +: 12]       = {s_col[g], s_row[g], s_dir[g], s_hmask[g]};
            assign ships_seg_flat[g*21 +: 21]   = {seg_c0[g], seg_r0[g], seg_c1[g], seg_r1[g], seg_c2[g], seg_r2[g]};
        end
    endgenerate

    assign p1_hp = {1'b0, s_hp[0]} + {1'b0, s_hp[1]} + {1'b0, s_hp[2]};
    assign p2_hp = {1'b0, s_hp[3]} + {1'b0, s_hp[4]} + {1'b0, s_hp[5]};

    assign sync_state_pay = `PACK_SYNC_STATE(
        screen, turn, winner, freeze_p1, freeze_p2,
        rounds_left, round_limit_en, p1_ready, p2_ready, charge_move_cnt,
        sonar_ttl, p1_hp, p2_hp,
        slot0, slot1, last_skill, last_skill_seq
    );

    wire [7:0] mark_tile_idx = ({4'd0, mark_wrow} * 8'd14) + {4'd0, mark_wcol};

    always @(posedge clk) begin
        if (!rst_n) begin
            // Default valid non-overlapping fleet positions
            s_col[0] <= 4'd1; s_row[0] <= 3'd1; s_dir[0] <= DIR_E; s_hmask[0] <= 3'b000;
            s_col[1] <= 4'd1; s_row[1] <= 3'd3; s_dir[1] <= DIR_E; s_hmask[1] <= 3'b000;
            s_col[2] <= 4'd1; s_row[2] <= 3'd5; s_dir[2] <= DIR_E; s_hmask[2] <= 3'b000;

            s_col[3] <= 4'd8; s_row[3] <= 3'd1; s_dir[3] <= DIR_E; s_hmask[3] <= 3'b000;
            s_col[4] <= 4'd8; s_row[4] <= 3'd3; s_dir[4] <= DIR_E; s_hmask[4] <= 3'b000;
            s_col[5] <= 4'd8; s_row[5] <= 3'd5; s_dir[5] <= DIR_E; s_hmask[5] <= 3'b000;

            shot_marks      <= 224'd0;
            screen          <= SCR_MENU;
            turn            <= TURN_NONE;
            winner          <= WIN_NONE;
            round_limit_en  <= 1'b1; // default: Timed (15 rounds)
            rounds_left     <= DEFAULT_ROUNDS;
            round_half      <= 1'b0;
            p1_ready        <= 1'b0;
            p2_ready        <= 1'b0;
            freeze_p1       <= 1'b0;
            freeze_p2       <= 1'b0;

            slot0           <= SKILL_EMPTY;
            slot1           <= SKILL_EMPTY;
            charge_move_cnt <= 1'b0;
            last_skill      <= LAST_SHOVE;
            last_skill_seq  <= 4'd0;

            sonar_ttl       <= 2'd0;
            sonar_p1_col    <= 4'd7;
            sonar_p1_row    <= 3'd0;
            sonar_p1_det    <= 1'b0;
            sonar_p2_col    <= 4'd0;
            sonar_p2_row    <= 3'd0;
            sonar_p2_det    <= 1'b0;
        end else begin
            if (clear_board) begin
                s_col[0] <= 4'd1; s_row[0] <= 3'd1; s_dir[0] <= DIR_E; s_hmask[0] <= 3'b000;
                s_col[1] <= 4'd1; s_row[1] <= 3'd3; s_dir[1] <= DIR_E; s_hmask[1] <= 3'b000;
                s_col[2] <= 4'd1; s_row[2] <= 3'd5; s_dir[2] <= DIR_E; s_hmask[2] <= 3'b000;

                s_col[3] <= 4'd8; s_row[3] <= 3'd1; s_dir[3] <= DIR_E; s_hmask[3] <= 3'b000;
                s_col[4] <= 4'd8; s_row[4] <= 3'd3; s_dir[4] <= DIR_E; s_hmask[4] <= 3'b000;
                s_col[5] <= 4'd8; s_row[5] <= 3'd5; s_dir[5] <= DIR_E; s_hmask[5] <= 3'b000;

                shot_marks      <= 224'd0;
                p1_ready        <= 1'b0;
                p2_ready        <= 1'b0;
                freeze_p1       <= 1'b0;
                freeze_p2       <= 1'b0;
                round_half      <= 1'b0;
                slot0           <= SKILL_EMPTY;
                slot1           <= SKILL_EMPTY;
                charge_move_cnt <= 1'b0;
                sonar_ttl       <= 2'd0;
                sonar_p1_det    <= 1'b0;
                sonar_p2_det    <= 1'b0;
            end

            if (p1_ship_we && (p1_ship_widx <= 2'd2)) begin
                s_col[p1_ship_widx]   <= p1_ship_wcol;
                s_row[p1_ship_widx]   <= p1_ship_wrow;
                s_dir[p1_ship_widx]   <= p1_ship_wdir;
                s_hmask[p1_ship_widx] <= (p1_ship_widx == SHIP_BB) ? p1_ship_whmask : {1'b0, p1_ship_whmask[1:0]};
            end

            if (p2_ship_we && (p2_ship_widx <= 2'd2)) begin
                s_col[p2_ship_widx + 3'd3]   <= p2_ship_wcol;
                s_row[p2_ship_widx + 3'd3]   <= p2_ship_wrow;
                s_dir[p2_ship_widx + 3'd3]   <= p2_ship_wdir;
                s_hmask[p2_ship_widx + 3'd3] <= (p2_ship_widx == SHIP_BB) ? p2_ship_whmask : {1'b0, p2_ship_whmask[1:0]};
            end

            if (mark_we && (mark_wcol < 4'd14)) begin
                shot_marks[mark_tile_idx * 2 +: 2] <= mark_wval;
            end

            if (ctrl_we) begin
                screen         <= ctrl_screen_in;
                turn           <= ctrl_turn_in;
                winner         <= ctrl_winner_in;
                round_limit_en <= ctrl_round_lim_en_in;
                rounds_left    <= ctrl_rounds_left_in;
                round_half     <= ctrl_round_half_in;
                p1_ready       <= ctrl_p1_ready_in;
                p2_ready       <= ctrl_p2_ready_in;
                freeze_p1      <= ctrl_freeze_p1_in;
                freeze_p2      <= ctrl_freeze_p2_in;
            end

            if (skill_we) begin
                slot0           <= skill_slot0_in;
                slot1           <= skill_slot1_in;
                charge_move_cnt <= skill_charge_cnt_in;
                last_skill      <= skill_last_in;
                last_skill_seq  <= skill_last_seq_in;
            end

            if (sonar_we) begin
                sonar_ttl    <= sonar_ttl_in;
                sonar_p1_col <= sonar_p1_col_in;
                sonar_p1_row <= sonar_p1_row_in;
                sonar_p1_det <= sonar_p1_det_in;
                sonar_p2_col <= sonar_p2_col_in;
                sonar_p2_row <= sonar_p2_row_in;
                sonar_p2_det <= sonar_p2_det_in;
            end
        end
    end

endmodule
