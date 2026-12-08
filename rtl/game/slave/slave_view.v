`timescale 1ns / 1ps

// module: slave_view
// purpose: local private display state mirror for Slave P1 (IS_P2=0) or P2 (IS_P2=1).
//          stores own 3 ships (positions, orientation, hit_mask), revealed enemy ships
//          (only populated when Master sends SHIP_SYNC with is_enemy=1), 14x8 shot marker
//          grid (updated on re-fire, preserved on Shove), private 2x2 Sonar box (auto-hidden
//          when sonar_ttl == 0), HUD fields, and event banner trigger (last_skill_seq edge).

module slave_view #(
    parameter [0:0]   IS_P2         = 1'b0,
    parameter integer BANNER_CYCLES = 300_000_000 // 3.0 s banner hold at 100 MHz
)(
    input  wire         clk,
    input  wire         rst_n,

    // Local placement update port (from slave_game_fsm during PLACEMENT)
    input  wire         local_ship_we,
    input  wire [1:0]   local_ship_widx,
    input  wire [3:0]   local_ship_wcol,
    input  wire [2:0]   local_ship_wrow,
    input  wire [1:0]   local_ship_wdir,

    // Decoded SYNC_STATE inputs (from slave_bridge)
    input  wire         rx_sync_valid,
    input  wire [1:0]   rx_screen,
    input  wire [1:0]   rx_turn,
    input  wire [1:0]   rx_winner,
    input  wire         rx_freeze_p1,
    input  wire         rx_freeze_p2,
    input  wire [3:0]   rx_rounds_left,
    input  wire         rx_round_lim_en,
    input  wire         rx_p1_ready,
    input  wire         rx_p2_ready,
    input  wire         rx_charge_cnt,
    input  wire [1:0]   rx_sonar_ttl,
    input  wire [2:0]   rx_p1_hp,
    input  wire [2:0]   rx_p2_hp,
    input  wire [2:0]   rx_slot0,
    input  wire [2:0]   rx_slot1,
    input  wire [1:0]   rx_last_skill,
    input  wire [3:0]   rx_last_seq,

    // Decoded SHOT_RES inputs (from slave_bridge)
    input  wire         rx_shot_valid,
    input  wire         rx_shot_shooter_p2,
    input  wire [3:0]   rx_shot_col,
    input  wire [2:0]   rx_shot_row,
    input  wire [1:0]   rx_shot_res,

    // Decoded SHIP_SYNC inputs (from slave_bridge)
    input  wire         rx_ship_valid,
    input  wire [1:0]   rx_ship_idx,
    input  wire         rx_ship_is_enemy,
    input  wire [1:0]   rx_ship_dir,
    input  wire [2:0]   rx_ship_hmask,
    input  wire         rx_ship_alive,
    input  wire [3:0]   rx_ship_col,
    input  wire [2:0]   rx_ship_row,

    // Decoded SONAR_SYNC inputs (from slave_bridge)
    input  wire         rx_sonar_valid,
    input  wire         rx_sonar_en,
    input  wire [3:0]   rx_sonar_col,
    input  wire [2:0]   rx_sonar_row,
    input  wire         rx_sonar_det,

    // Own 3 ships (packed 12 bits each: {col[3:0], row[2:0], dir[1:0], hit_mask[2:0]})
    output wire [35:0]  own_ships_flat,
    output wire [2:0]   own_ships_alive,
    output wire [5:0]   own_ships_hp_flat,
    output wire [62:0]  own_ships_seg_flat, // 3 x {c0,r0,c1,r1,c2,r2} = 63 bits

    // Revealed Enemy 3 ships (only valid where enemy_ships_revealed[i] == 1)
    output wire [35:0]  enemy_ships_flat,
    output wire [2:0]   enemy_ships_alive,
    output reg  [2:0]   enemy_ships_revealed,

    // 14x8 shot marker grid (2 bits/tile, idx = row*14 + col)
    output reg  [223:0] shot_marks,

    // Last shot feedback
    output reg          last_shot_valid,
    output reg          last_shot_shooter_p2,
    output reg  [3:0]   last_shot_col,
    output reg  [2:0]   last_shot_row,
    output reg  [1:0]   last_shot_res,

    // HUD fields (from authoritative SYNC_STATE)
    output reg  [1:0]   screen,
    output reg  [1:0]   turn,
    output reg  [1:0]   winner,
    output reg          round_limit_en,
    output reg  [3:0]   rounds_left,
    output reg          p1_ready,
    output reg          p2_ready,
    output reg          freeze_p1,
    output reg          freeze_p2,
    output reg  [2:0]   p1_hp,
    output reg  [2:0]   p2_hp,
    output reg  [2:0]   slot0,
    output reg  [2:0]   slot1,
    output reg          charge_move_cnt,
    output reg  [1:0]   last_skill,
    output reg  [3:0]   last_skill_seq,
    output reg          sync_rx_seen,

    // Private 2x2 Sonar box (auto-hidden when sonar_ttl == 0)
    output reg          sonar_valid,
    output reg  [1:0]   sonar_ttl,
    output reg  [3:0]   sonar_col,
    output reg  [2:0]   sonar_row,
    output reg          sonar_det,

    // Event banner outputs (triggered on last_skill_seq change)
    output reg          banner_pulse,
    output reg          banner_active,
    output reg  [1:0]   banner_skill
);

    `include "game_defs.vh"

    localparam [3:0] OWN_DEF_COL = IS_P2 ? 4'd8 : 4'd1;
    localparam [3:0] EN_DEF_COL  = IS_P2 ? 4'd1 : 4'd8;
    localparam [3:0] SNR_DEF_COL = IS_P2 ? 4'd0 : 4'd7;

    // Own 3 ships (0=BB, 1=CR, 2=PB)
    reg [3:0] own_col   [0:2];
    reg [2:0] own_row   [0:2];
    reg [1:0] own_dir   [0:2];
    reg [2:0] own_hmask [0:2];

    // Revealed enemy 3 ships (0=BB, 1=CR, 2=PB)
    reg [3:0] en_col    [0:2];
    reg [2:0] en_row    [0:2];
    reg [1:0] en_dir    [0:2];
    reg [2:0] en_hmask  [0:2];
    reg       en_alive  [0:2];

    wire [3:0] own_c0 [0:2];
    wire [2:0] own_r0 [0:2];
    wire [3:0] own_c1 [0:2];
    wire [2:0] own_r1 [0:2];
    wire [3:0] own_c2 [0:2];
    wire [2:0] own_r2 [0:2];
    wire [1:0] own_hp [0:2];

    genvar g;
    generate
        for (g = 0; g < 3; g = g + 1) begin : gen_own_ships
            localparam [1:0] G_IDX = g;

            wire [1:0] unused_len;
            wire       unused_s2;
            wire       unused_ib;
            wire       unused_qh;
            wire [1:0] unused_qs;

            ship_geom u_own_geom (
                .owner_p2  (IS_P2),
                .ship_idx  (G_IDX),
                .bow_col   (own_col[g]),
                .bow_row   (own_row[g]),
                .dir       (own_dir[g]),
                .qry_col   (4'd0),
                .qry_row   (3'd0),
                .ship_len  (unused_len),
                .seg2_en   (unused_s2),
                .c0        (own_c0[g]),
                .r0        (own_r0[g]),
                .c1        (own_c1[g]),
                .r1        (own_r1[g]),
                .c2        (own_c2[g]),
                .r2        (own_r2[g]),
                .in_bounds (unused_ib),
                .qry_hit   (unused_qh),
                .qry_seg   (unused_qs)
            );

            if (G_IDX == SHIP_BB) begin : gen_bb_hp
                assign own_hp[g] = 2'd3 - ({1'b0, own_hmask[g][0]} + {1'b0, own_hmask[g][1]} + {1'b0, own_hmask[g][2]});
            end else begin : gen_2_hp
                assign own_hp[g] = 2'd2 - ({1'b0, own_hmask[g][0]} + {1'b0, own_hmask[g][1]});
            end

            assign own_ships_alive[g]             = (own_hp[g] != 2'd0);
            assign own_ships_hp_flat[g*2 +: 2]    = own_hp[g];
            assign own_ships_flat[g*12 +: 12]     = {own_col[g], own_row[g], own_dir[g], own_hmask[g]};
            assign own_ships_seg_flat[g*21 +: 21] = {own_c0[g], own_r0[g], own_c1[g], own_r1[g], own_c2[g], own_r2[g]};

            assign enemy_ships_flat[g*12 +: 12]   = {en_col[g], en_row[g], en_dir[g], en_hmask[g]};
            assign enemy_ships_alive[g]           = en_alive[g];
        end
    endgenerate

    wire [7:0] shot_tile_idx = ({4'd0, rx_shot_row} * 8'd14) + {4'd0, rx_shot_col};

    reg        skill_seq_init;
    reg [28:0] banner_cnt;

    always @(posedge clk) begin
        if (!rst_n) begin
            own_col[0] <= OWN_DEF_COL; own_row[0] <= 3'd1; own_dir[0] <= DIR_E; own_hmask[0] <= 3'b000;
            own_col[1] <= OWN_DEF_COL; own_row[1] <= 3'd3; own_dir[1] <= DIR_E; own_hmask[1] <= 3'b000;
            own_col[2] <= OWN_DEF_COL; own_row[2] <= 3'd5; own_dir[2] <= DIR_E; own_hmask[2] <= 3'b000;

            en_col[0] <= EN_DEF_COL; en_row[0] <= 3'd1; en_dir[0] <= DIR_E; en_hmask[0] <= 3'b000; en_alive[0] <= 1'b1;
            en_col[1] <= EN_DEF_COL; en_row[1] <= 3'd3; en_dir[1] <= DIR_E; en_hmask[1] <= 3'b000; en_alive[1] <= 1'b1;
            en_col[2] <= EN_DEF_COL; en_row[2] <= 3'd5; en_dir[2] <= DIR_E; en_hmask[2] <= 3'b000; en_alive[2] <= 1'b1;
            enemy_ships_revealed <= 3'b000;

            shot_marks           <= 224'd0;
            last_shot_valid      <= 1'b0;
            last_shot_shooter_p2 <= 1'b0;
            last_shot_col        <= 4'd0;
            last_shot_row        <= 3'd0;
            last_shot_res        <= SHOT_MISS;

            screen               <= SCR_MENU;
            turn                 <= TURN_NONE;
            winner               <= WIN_NONE;
            round_limit_en       <= 1'b1;
            rounds_left          <= DEFAULT_ROUNDS;
            p1_ready             <= 1'b0;
            p2_ready             <= 1'b0;
            freeze_p1            <= 1'b0;
            freeze_p2            <= 1'b0;
            p1_hp                <= FLEET_MAX_HP;
            p2_hp                <= FLEET_MAX_HP;
            slot0                <= SKILL_EMPTY;
            slot1                <= SKILL_EMPTY;
            charge_move_cnt      <= 1'b0;
            last_skill           <= LAST_SHOVE;
            last_skill_seq       <= 4'd0;
            sync_rx_seen         <= 1'b0;

            sonar_valid          <= 1'b0;
            sonar_ttl            <= 2'd0;
            sonar_col            <= SNR_DEF_COL;
            sonar_row            <= 3'd0;
            sonar_det            <= 1'b0;

            skill_seq_init       <= 1'b0;
            banner_pulse         <= 1'b0;
            banner_active        <= 1'b0;
            banner_skill         <= LAST_SHOVE;
            banner_cnt           <= 29'd0;
        end else begin
            banner_pulse <= 1'b0;

            // Banner hold countdown
            if (banner_active) begin
                if (banner_cnt == 29'd0) begin
                    banner_active <= 1'b0;
                end else begin
                    banner_cnt <= banner_cnt - 29'd1;
                end
            end

            // Local placement move/rotate write (lower priority than authoritative Master SHIP_SYNC)
            if (local_ship_we && (local_ship_widx <= 2'd2)) begin
                own_col[local_ship_widx]   <= local_ship_wcol;
                own_row[local_ship_widx]   <= local_ship_wrow;
                own_dir[local_ship_widx]   <= local_ship_wdir;
                own_hmask[local_ship_widx] <= 3'b000;
            end

            // Authoritative SHIP_SYNC from Master
            if (rx_ship_valid && (rx_ship_idx <= 2'd2)) begin
                if (!rx_ship_is_enemy) begin
                    own_col[rx_ship_idx]   <= rx_ship_col;
                    own_row[rx_ship_idx]   <= rx_ship_row;
                    own_dir[rx_ship_idx]   <= rx_ship_dir;
                    own_hmask[rx_ship_idx] <= (rx_ship_idx == SHIP_BB) ? rx_ship_hmask : {1'b0, rx_ship_hmask[1:0]};
                end else begin
                    en_col[rx_ship_idx]               <= rx_ship_col;
                    en_row[rx_ship_idx]               <= rx_ship_row;
                    en_dir[rx_ship_idx]               <= rx_ship_dir;
                    en_hmask[rx_ship_idx]             <= (rx_ship_idx == SHIP_BB) ? rx_ship_hmask : {1'b0, rx_ship_hmask[1:0]};
                    en_alive[rx_ship_idx]             <= rx_ship_alive;
                    enemy_ships_revealed[rx_ship_idx] <= 1'b1;
                end
            end

            // Authoritative SHOT_RES from Master (updates marker on re-fire; preserved on Shove)
            if (rx_shot_valid && (rx_shot_col < 4'd14)) begin
                shot_marks[shot_tile_idx * 2 +: 2] <= (rx_shot_res == SHOT_MISS) ? MARK_MISS : MARK_HIT;
                last_shot_valid      <= 1'b1;
                last_shot_shooter_p2 <= rx_shot_shooter_p2;
                last_shot_col        <= rx_shot_col;
                last_shot_row        <= rx_shot_row;
                last_shot_res        <= rx_shot_res;
            end

            // Authoritative private SONAR_SYNC from Master
            if (rx_sonar_valid) begin
                sonar_valid <= rx_sonar_en;
                sonar_col   <= rx_sonar_col;
                sonar_row   <= rx_sonar_row;
                sonar_det   <= rx_sonar_det;
            end

            // Authoritative SYNC_STATE from Master
            if (rx_sync_valid) begin
                sync_rx_seen    <= 1'b1;
                screen          <= rx_screen;
                turn            <= rx_turn;
                winner          <= rx_winner;
                freeze_p1       <= rx_freeze_p1;
                freeze_p2       <= rx_freeze_p2;
                rounds_left     <= rx_rounds_left;
                round_limit_en  <= rx_round_lim_en;
                p1_ready        <= rx_p1_ready;
                p2_ready        <= rx_p2_ready;
                charge_move_cnt <= rx_charge_cnt;
                sonar_ttl       <= rx_sonar_ttl;
                p1_hp           <= rx_p1_hp;
                p2_hp           <= rx_p2_hp;
                slot0           <= rx_slot0;
                slot1           <= rx_slot1;
                last_skill      <= rx_last_skill;

                // Auto-hide Sonar box when sonar_ttl reaches 0
                if (rx_sonar_ttl == 2'd0) begin
                    sonar_valid <= 1'b0;
                end

                // Detect new global skill cast via last_skill_seq edge
                if (!skill_seq_init) begin
                    skill_seq_init <= 1'b1;
                    last_skill_seq <= rx_last_seq;
                end else if (rx_last_seq != last_skill_seq) begin
                    last_skill_seq <= rx_last_seq;
                    if ((rx_screen == SCR_BATTLE) || (rx_screen == SCR_VICTORY)) begin
                        banner_pulse  <= 1'b1;
                        banner_active <= 1'b1;
                        banner_skill  <= rx_last_skill;
                        banner_cnt    <= (BANNER_CYCLES > 0) ? (BANNER_CYCLES - 1) : 29'd0;
                    end
                end

                // Clean battle artifacts when in MENU or PLACEMENT
                if (rx_screen == SCR_MENU) begin
                    own_col[0] <= OWN_DEF_COL; own_row[0] <= 3'd1; own_dir[0] <= DIR_E; own_hmask[0] <= 3'b000;
                    own_col[1] <= OWN_DEF_COL; own_row[1] <= 3'd3; own_dir[1] <= DIR_E; own_hmask[1] <= 3'b000;
                    own_col[2] <= OWN_DEF_COL; own_row[2] <= 3'd5; own_dir[2] <= DIR_E; own_hmask[2] <= 3'b000;

                    enemy_ships_revealed <= 3'b000;
                    shot_marks           <= 224'd0;
                    last_shot_valid      <= 1'b0;
                    sonar_valid          <= 1'b0;
                    sonar_det            <= 1'b0;
                    banner_active        <= 1'b0;
                    banner_cnt           <= 29'd0;
                end else if (rx_screen == SCR_PLACEMENT) begin
                    // Never clobber own_ships here (ST_INIT_PLACE / RESYNC_BURST sends SHIP_SYNC first)
                    enemy_ships_revealed <= 3'b000;
                    shot_marks           <= 224'd0;
                    last_shot_valid      <= 1'b0;
                    sonar_valid          <= 1'b0;
                    sonar_det            <= 1'b0;
                    banner_active        <= 1'b0;
                    banner_cnt           <= 29'd0;
                end
            end
        end
    end

endmodule
