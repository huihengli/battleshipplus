`timescale 1ns / 1ps

// module: vga_renderer
// purpose: 640x480 @ 60 Hz 12-bit RGB444 pixel generator for BattleshipPlus.
//          supports both Master global view (VIEW_MASTER=1) and Slave private view
//          (VIEW_MASTER=0, IS_P2=0/1).
//          uses power-of-2 32x32 tiles & 8x8 / 16x16 text cells (zero hardware division)
//          and captures a tear-free vertical-blanking snapshot in the 25 MHz clock domain.

module vga_renderer #(
    parameter [0:0] VIEW_MASTER = 1'b1,
    parameter [0:0] IS_P2       = 1'b0
)(
    input  wire         clk_pix,
    input  wire         rst_n,

    // Inputs from vga_timing
    input  wire [9:0]   pix_x,
    input  wire [9:0]   pix_y,
    input  wire         video_active,
    input  wire         hsync_in,
    input  wire         vsync_in,

    // Unified game state view bus (from 100 MHz game core, latched during VBLANK)
    input  wire [71:0]  ships_flat,      // 6 x {col[3:0], row[2:0], dir[1:0], hit_mask[2:0]}
    input  wire [5:0]   ships_alive,     // [2:0]=P1, [5:3]=P2
    input  wire [5:0]   ships_visible,   // visibility mask (fog-of-war enforced here)
    input  wire [223:0] shot_marks,      // 112 tiles x 2 bits, idx = (row*14 + col)*2

    input  wire [1:0]   screen,
    input  wire [1:0]   turn,
    input  wire [1:0]   winner,
    input  wire         round_limit_en,
    input  wire [3:0]   rounds_left,
    input  wire         p1_ready,
    input  wire         p2_ready,
    input  wire         freeze_p1,
    input  wire         freeze_p2,
    input  wire [2:0]   p1_hp,
    input  wire [2:0]   p2_hp,
    input  wire [2:0]   slot0,
    input  wire [2:0]   slot1,
    input  wire         charge_move_cnt,

    input  wire [1:0]   sonar_ttl,
    input  wire         sonar_p1_valid,
    input  wire [3:0]   sonar_p1_col,
    input  wire [2:0]   sonar_p1_row,
    input  wire         sonar_p1_det,
    input  wire         sonar_p2_valid,
    input  wire [3:0]   sonar_p2_col,
    input  wire [2:0]   sonar_p2_row,
    input  wire         sonar_p2_det,

    // Slave-specific UI inputs (tie low on Master)
    input  wire [1:0]   sel_ship,
    input  wire         local_ready,
    input  wire [3:0]   aim_col,
    input  wire [2:0]   aim_row,
    input  wire         banner_active,
    input  wire [1:0]   banner_skill,

    // Link health (on Slave, wire link_ok to link_ok_p1 and 1'b1 to link_ok_p2)
    input  wire         link_ok_p1,
    input  wire         link_ok_p2,

    // Registered VGA outputs (1-cycle pipelined)
    output reg          vga_hs,
    output reg          vga_vs,
    output reg  [3:0]   vga_r,
    output reg  [3:0]   vga_g,
    output reg  [3:0]   vga_b
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // 1. Vertical-blanking state snapshot (tear-free + 0-LUT 100->25 MHz CDC)
    // -------------------------------------------------------------------------
    reg         snap_init;
    reg [71:0]  r_ships_flat;
    reg [5:0]   r_ships_alive;
    reg [5:0]   r_ships_visible;
    reg [223:0] r_shot_marks;
    reg [1:0]   r_screen, r_turn, r_winner;
    reg         r_round_lim_en;
    reg [3:0]   r_rounds_left;
    reg         r_p1_ready, r_p2_ready, r_freeze_p1, r_freeze_p2;
    reg [2:0]   r_p1_hp, r_p2_hp;
    reg [2:0]   r_slot0, r_slot1;
    reg         r_charge_cnt;
    reg [1:0]   r_sonar_ttl;
    reg         r_snr_p1_v, r_snr_p1_det, r_snr_p2_v, r_snr_p2_det;
    reg [3:0]   r_snr_p1_c, r_snr_p2_c;
    reg [2:0]   r_snr_p1_r, r_snr_p2_r;
    reg [1:0]   r_sel_ship;
    reg         r_local_ready;
    reg [3:0]   r_aim_col;
    reg [2:0]   r_aim_row;
    reg         r_banner_active;
    reg [1:0]   r_banner_skill;
    reg         r_link_ok_p1, r_link_ok_p2;

    wire in_vblank = (pix_y >= 10'd480);

    always @(posedge clk_pix) begin
        if (!rst_n) begin
            snap_init       <= 1'b0;
            r_ships_flat    <= 72'd0;
            r_ships_alive   <= 6'd0;
            r_ships_visible <= 6'd0;
            r_shot_marks    <= 224'd0;
            r_screen        <= SCR_MENU;
            r_turn          <= TURN_NONE;
            r_winner        <= WIN_NONE;
            r_round_lim_en  <= 1'b1;
            r_rounds_left   <= DEFAULT_ROUNDS;
            r_p1_ready      <= 1'b0;
            r_p2_ready      <= 1'b0;
            r_freeze_p1     <= 1'b0;
            r_freeze_p2     <= 1'b0;
            r_p1_hp         <= FLEET_MAX_HP;
            r_p2_hp         <= FLEET_MAX_HP;
            r_slot0         <= SKILL_EMPTY;
            r_slot1         <= SKILL_EMPTY;
            r_charge_cnt    <= 1'b0;
            r_sonar_ttl     <= 2'd0;
            r_snr_p1_v      <= 1'b0;
            r_snr_p1_c      <= 4'd7;
            r_snr_p1_r      <= 3'd0;
            r_snr_p1_det    <= 1'b0;
            r_snr_p2_v      <= 1'b0;
            r_snr_p2_c      <= 4'd0;
            r_snr_p2_r      <= 3'd0;
            r_snr_p2_det    <= 1'b0;
            r_sel_ship      <= SHIP_BB;
            r_local_ready   <= 1'b0;
            r_aim_col       <= 4'd10;
            r_aim_row       <= 3'd3;
            r_banner_active <= 1'b0;
            r_banner_skill  <= LAST_SHOVE;
            r_link_ok_p1    <= 1'b0;
            r_link_ok_p2    <= 1'b0;
        end else if (!snap_init || in_vblank) begin
            snap_init       <= 1'b1;
            r_ships_flat    <= ships_flat;
            r_ships_alive   <= ships_alive;
            r_ships_visible <= ships_visible;
            r_shot_marks    <= shot_marks;
            r_screen        <= screen;
            r_turn          <= turn;
            r_winner        <= winner;
            r_round_lim_en  <= round_limit_en;
            r_rounds_left   <= rounds_left;
            r_p1_ready      <= p1_ready;
            r_p2_ready      <= p2_ready;
            r_freeze_p1     <= freeze_p1;
            r_freeze_p2     <= freeze_p2;
            r_p1_hp         <= p1_hp;
            r_p2_hp         <= p2_hp;
            r_slot0         <= slot0;
            r_slot1         <= slot1;
            r_charge_cnt    <= charge_move_cnt;
            r_sonar_ttl     <= sonar_ttl;
            r_snr_p1_v      <= sonar_p1_valid;
            r_snr_p1_c      <= sonar_p1_col;
            r_snr_p1_r      <= sonar_p1_row;
            r_snr_p1_det    <= sonar_p1_det;
            r_snr_p2_v      <= sonar_p2_valid;
            r_snr_p2_c      <= sonar_p2_col;
            r_snr_p2_r      <= sonar_p2_row;
            r_snr_p2_det    <= sonar_p2_det;
            r_sel_ship      <= sel_ship;
            r_local_ready   <= local_ready;
            r_aim_col       <= aim_col;
            r_aim_row       <= aim_row;
            r_banner_active <= banner_active;
            r_banner_skill  <= banner_skill;
            r_link_ok_p1    <= link_ok_p1;
            r_link_ok_p2    <= link_ok_p2;
        end
    end

    // -------------------------------------------------------------------------
    // 2. Color Palette (12-bit RGB444 matching docs/game_design_spec.md)
    // -------------------------------------------------------------------------
    localparam [11:0] COL_BG_HUD     = 12'h112;
    localparam [11:0] COL_BG_MARGIN  = 12'h012;
    localparam [11:0] COL_BORDER_UI  = 12'h469;
    localparam [11:0] COL_WATER_A    = 12'h124;
    localparam [11:0] COL_WATER_B    = 12'h125;
    localparam [11:0] COL_GRID       = 12'h358;
    localparam [11:0] COL_DIVIDER    = 12'hFFF;

    localparam [11:0] COL_SHIP_OK    = 12'hBBB;
    localparam [11:0] COL_SHIP_HI    = 12'hEEE;
    localparam [11:0] COL_SHIP_DMG   = 12'hF52;
    localparam [11:0] COL_SHIP_SUNK  = 12'h811;
    localparam [11:0] COL_SHIP_DARK  = 12'h400;

    localparam [11:0] COL_MARK_MISS  = 12'h8EF;
    localparam [11:0] COL_MARK_HIT   = 12'hF22;
    localparam [11:0] COL_RETICLE    = 12'hFF0;

    localparam [11:0] COL_SONAR_DET  = 12'h4F4;
    localparam [11:0] COL_SONAR_DET2 = 12'hFB0;
    localparam [11:0] COL_SONAR_CLR  = 12'h4DF;
    localparam [11:0] COL_FREEZE     = 12'h4DF;

    localparam [11:0] COL_WHITE      = 12'hFFF;
    localparam [11:0] COL_GRAY       = 12'h889;
    localparam [11:0] COL_GREEN      = 12'h3E5;
    localparam [11:0] COL_RED        = 12'hF33;
    localparam [11:0] COL_AMBER      = 12'hFA2;
    localparam [11:0] COL_CYAN       = 12'h6EF;
    localparam [11:0] COL_CARD_BG    = 12'h224;
    localparam [11:0] COL_CARD_EMPTY = 12'h113;

    // -------------------------------------------------------------------------
    // 3. Battlefield 32x32 Power-of-2 Grid Decoder (ZERO hardware division)
    // -------------------------------------------------------------------------
    localparam [9:0] GRID_X0 = 10'd96;
    localparam [9:0] GRID_X1 = 10'd544; // 96 + 14*32
    localparam [9:0] GRID_Y0 = 10'd80;
    localparam [9:0] GRID_Y1 = 10'd336; // 80 + 8*32

    wire in_grid = (pix_x >= GRID_X0) && (pix_x < GRID_X1) &&
                   (pix_y >= GRID_Y0) && (pix_y < GRID_Y1);

    wire [8:0] rel_x    = pix_x - GRID_X0; // 0..447
    wire [7:0] rel_y    = pix_y - GRID_Y0; // 0..255
    wire [3:0] tile_col = rel_x[8:5];      // 0..13 (bit-shift >> 5)
    wire [2:0] tile_row = rel_y[7:5];      // 0..7  (bit-shift >> 5)
    wire [4:0] loc_x    = rel_x[4:0];      // 0..31
    wire [4:0] loc_y    = rel_y[4:0];      // 0..31

    // tile_idx = tile_row * 14 + tile_col = (row<<3) + (row<<2) + (row<<1) + col
    wire [6:0] tile_idx = ({1'b0, tile_row, 3'b000}) +
                          ({2'b00, tile_row, 2'b00}) +
                          ({3'b000, tile_row, 1'b0}) +
                          {3'b000, tile_col};

    wire [1:0] cur_mark = in_grid ? r_shot_marks[tile_idx * 2 +: 2] : MARK_NONE;

    // -------------------------------------------------------------------------
    // 4. 6-Ship Geometry Query (reuses shared ship_geom primitive)
    // -------------------------------------------------------------------------
    wire [5:0] ship_hit;
    wire [1:0] ship_seg [0:5];
    wire [2:0] ship_hm  [0:5];

    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_vga_ships
            localparam [0:0] G_P2  = (g >= 3) ? 1'b1 : 1'b0;
            localparam [1:0] G_IDX = (g >= 3) ? (g - 3) : g;

            wire [3:0] s_c  = r_ships_flat[g*12 + 8 +: 4];
            wire [2:0] s_r  = r_ships_flat[g*12 + 5 +: 3];
            wire [1:0] s_d  = r_ships_flat[g*12 + 3 +: 2];
            assign ship_hm[g] = r_ships_flat[g*12 + 0 +: 3];

            wire [1:0] u_len;
            wire       u_s2, u_ib;
            wire [3:0] u_c0, u_c1, u_c2;
            wire [2:0] u_r0, u_r1, u_r2;
            wire       q_hit;

            ship_geom u_geom (
                .owner_p2  (G_P2),
                .ship_idx  (G_IDX),
                .bow_col   (s_c),
                .bow_row   (s_r),
                .dir       (s_d),
                .qry_col   (tile_col),
                .qry_row   (tile_row),
                .ship_len  (u_len),
                .seg2_en   (u_s2),
                .c0        (u_c0),
                .r0        (u_r0),
                .c1        (u_c1),
                .r1        (u_r1),
                .c2        (u_c2),
                .r2        (u_r2),
                .in_bounds (u_ib),
                .qry_hit   (q_hit),
                .qry_seg   (ship_seg[g])
            );

            assign ship_hit[g] = in_grid && r_ships_visible[g] && q_hit;
        end
    endgenerate

    // Resolve whichever visible ship occupies (tile_col, tile_row)
    reg       tile_has_ship;
    reg       tile_ship_alive;
    reg       tile_ship_seg_dmg;
    reg       tile_ship_selected;

    wire [2:0] my_sel_gidx = IS_P2 ? ({1'b0, r_sel_ship} + 3'd3) : {1'b0, r_sel_ship};

    always @(*) begin
        tile_has_ship      = 1'b0;
        tile_ship_alive    = 1'b0;
        tile_ship_seg_dmg  = 1'b0;
        tile_ship_selected = 1'b0;

        if (ship_hit[0]) begin
            tile_has_ship      = 1'b1;
            tile_ship_alive    = r_ships_alive[0];
            tile_ship_seg_dmg  = ship_hm[0][ship_seg[0]];
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd0));
        end else if (ship_hit[1]) begin
            tile_has_ship      = 1'b1;
            tile_ship_alive    = r_ships_alive[1];
            tile_ship_seg_dmg  = ship_hm[1][ship_seg[1]];
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd1));
        end else if (ship_hit[2]) begin
            tile_has_ship      = 1'b1;
            tile_ship_alive    = r_ships_alive[2];
            tile_ship_seg_dmg  = ship_hm[2][ship_seg[2]];
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd2));
        end else if (ship_hit[3]) begin
            tile_has_ship      = 1'b1;
            tile_ship_alive    = r_ships_alive[3];
            tile_ship_seg_dmg  = ship_hm[3][ship_seg[3]];
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd3));
        end else if (ship_hit[4]) begin
            tile_has_ship      = 1'b1;
            tile_ship_alive    = r_ships_alive[4];
            tile_ship_seg_dmg  = ship_hm[4][ship_seg[4]];
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd4));
        end else if (ship_hit[5]) begin
            tile_has_ship      = 1'b1;
            tile_ship_alive    = r_ships_alive[5];
            tile_ship_seg_dmg  = ship_hm[5][ship_seg[5]];
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd5));
        end
    end

    // -------------------------------------------------------------------------
    // 5. Battlefield Element Geometry (Ships, Markers, Sonar 2x2, Reticle)
    // -------------------------------------------------------------------------
    wire ship_box    = (loc_x >= 5'd4) && (loc_x <= 5'd27) && (loc_y >= 5'd4) && (loc_y <= 5'd27);
    wire ship_bevel  = (loc_x == 5'd4) || (loc_y == 5'd4);
    wire ship_sel_bd = tile_ship_selected &&
                       (((loc_x == 5'd2 || loc_x == 5'd3 || loc_x == 5'd28 || loc_x == 5'd29) && (loc_y >= 5'd2 && loc_y <= 5'd29)) ||
                        ((loc_y == 5'd2 || loc_y == 5'd3 || loc_y == 5'd28 || loc_y == 5'd29) && (loc_x >= 5'd2 && loc_x <= 5'd29)));

    // Miss dot: octagonal ~radius 5 centered at (16,16)
    wire [4:0] dx_c = (loc_x >= 5'd16) ? (loc_x - 5'd16) : (5'd16 - loc_x);
    wire [4:0] dy_c = (loc_y >= 5'd16) ? (loc_y - 5'd16) : (5'd16 - loc_y);
    wire miss_dot   = (dx_c <= 5'd4) && (dy_c <= 5'd4) && ((dx_c + dy_c) <= 5'd6);

    // Hit cross: thick diagonal X in [7..24]
    wire [4:0] diag_a = (loc_x >= loc_y) ? (loc_x - loc_y) : (loc_y - loc_x);
    wire [5:0] sum_xy = {1'b0, loc_x} + {1'b0, loc_y};
    wire [5:0] diag_b = (sum_xy >= 6'd31) ? (sum_xy - 6'd31) : (6'd31 - sum_xy);
    wire hit_cross    = (loc_x >= 5'd7) && (loc_x <= 5'd24) &&
                        (loc_y >= 5'd7) && (loc_y <= 5'd24) &&
                        ((diag_a <= 5'd1) || (diag_b <= 6'd1));

    // Aiming reticle (Slave BATTLE mode only)
    wire on_aim_tile = !VIEW_MASTER && (r_screen == SCR_BATTLE) && in_grid &&
                       (tile_col == r_aim_col) && (tile_row == r_aim_row);
    wire aim_border  = on_aim_tile && (
                       (loc_x <= 5'd1) || (loc_x >= 5'd30) || (loc_y <= 5'd1) || (loc_y >= 5'd30) ||
                       ((loc_x == 5'd15 || loc_x == 5'd16) && (loc_y <= 5'd5 || loc_y >= 5'd26)) ||
                       ((loc_y == 5'd15 || loc_y == 5'd16) && (loc_x <= 5'd5 || loc_x >= 5'd26)));

    // 2x2 Sonar Overlay Box (P1 box in H-N, P2 box in A-G)
    wire snr_p1_en = (r_sonar_ttl > 2'd0) && r_snr_p1_v && (VIEW_MASTER || !IS_P2);
    wire snr_p2_en = (r_sonar_ttl > 2'd0) && r_snr_p2_v && (VIEW_MASTER ||  IS_P2);

    wire [9:0] s1_x0 = GRID_X0 + {1'b0, r_snr_p1_c, 5'b00000};
    wire [9:0] s1_x1 = s1_x0 + 10'd64;
    wire [9:0] s1_y0 = GRID_Y0 + {2'b00, r_snr_p1_r, 5'b00000};
    wire [9:0] s1_y1 = s1_y0 + 10'd64;

    wire on_snr1_in  = snr_p1_en && (pix_x >= s1_x0) && (pix_x < s1_x1) && (pix_y >= s1_y0) && (pix_y < s1_y1);
    wire on_snr1_bd  = on_snr1_in && (
                       (pix_x < (s1_x0 + 10'd3)) || (pix_x >= (s1_x1 - 10'd3)) ||
                       (pix_y < (s1_y0 + 10'd3)) || (pix_y >= (s1_y1 - 10'd3)));

    wire [9:0] s2_x0 = GRID_X0 + {1'b0, r_snr_p2_c, 5'b00000};
    wire [9:0] s2_x1 = s2_x0 + 10'd64;
    wire [9:0] s2_y0 = GRID_Y0 + {2'b00, r_snr_p2_r, 5'b00000};
    wire [9:0] s2_y1 = s2_y0 + 10'd64;

    wire on_snr2_in  = snr_p2_en && (pix_x >= s2_x0) && (pix_x < s2_x1) && (pix_y >= s2_y0) && (pix_y < s2_y1);
    wire on_snr2_bd  = on_snr2_in && (
                       (pix_x < (s2_x0 + 10'd3)) || (pix_x >= (s2_x1 - 10'd3)) ||
                       (pix_y < (s2_y0 + 10'd3)) || (pix_y >= (s2_y1 - 10'd3)));

    // Center G|H divider (3 px thick bright white line at x = 319..321)
    wire on_divider = in_grid && (pix_x >= 10'd319) && (pix_x <= 10'd321);
    wire on_grid_ln = in_grid && ((loc_x == 5'd0) || (loc_y == 5'd0) ||
                                  (pix_x == (GRID_X1 - 10'd1)) || (pix_y == (GRID_Y1 - 10'd1)));

    // -------------------------------------------------------------------------
    // 6. Power-of-2 Text Overlay Engine (1x 8x8 cells & 2x 16x16 cells)
    // -------------------------------------------------------------------------
    // Helper: pick character from a 4-bit decimal digit (0..9)
    function [6:0] dig_char;
        input [3:0] d;
        begin
            dig_char = 7'd48 + {3'd0, d};
        end
    endfunction

    // Helper: skill name char at position 0..7 (8 chars max)
    function [6:0] skill_char;
        input [2:0] sk;
        input [2:0] pos;
        begin
            case (sk)
                SKILL_SHOVE: case (pos)
                    3'd0: skill_char = "S"; 3'd1: skill_char = "H"; 3'd2: skill_char = "O";
                    3'd3: skill_char = "V"; 3'd4: skill_char = "E"; default: skill_char = " ";
                endcase
                SKILL_FREEZE: case (pos)
                    3'd0: skill_char = "F"; 3'd1: skill_char = "R"; 3'd2: skill_char = "E";
                    3'd3: skill_char = "E"; 3'd4: skill_char = "Z"; 3'd5: skill_char = "E";
                    default: skill_char = " ";
                endcase
                SKILL_RECOVERY: case (pos)
                    3'd0: skill_char = "R"; 3'd1: skill_char = "E"; 3'd2: skill_char = "C";
                    3'd3: skill_char = "O"; 3'd4: skill_char = "V"; 3'd5: skill_char = "E";
                    3'd6: skill_char = "R"; default: skill_char = " ";
                endcase
                SKILL_SONAR: case (pos)
                    3'd0: skill_char = "S"; 3'd1: skill_char = "O"; 3'd2: skill_char = "N";
                    3'd3: skill_char = "A"; 3'd4: skill_char = "R"; default: skill_char = " ";
                endcase
                default: case (pos)
                    3'd0: skill_char = "E"; 3'd1: skill_char = "M"; 3'd2: skill_char = "P";
                    3'd3: skill_char = "T"; 3'd4: skill_char = "Y"; default: skill_char = " ";
                endcase
            endcase
        end
    endfunction

    // Helper: skill accent color
    function [11:0] skill_color;
        input [2:0] sk;
        begin
            case (sk)
                SKILL_SHOVE:    skill_color = COL_AMBER;
                SKILL_FREEZE:   skill_color = COL_FREEZE;
                SKILL_RECOVERY: skill_color = COL_GREEN;
                SKILL_SONAR:    skill_color = COL_SONAR_DET;
                default:        skill_color = COL_GRAY;
            endcase
        end
    endfunction

    // Rounds tens/ones without division
    wire [3:0] rnd_tens = (r_rounds_left >= 4'd10) ? 4'd1 : 4'd0;
    wire [3:0] rnd_ones = (r_rounds_left >= 4'd10) ? (r_rounds_left - 4'd10) : r_rounds_left;

    // Select active character, font (row, col), and text color across screen zones
    reg [6:0]  txt_char;
    reg [2:0]  txt_row;
    reg [2:0]  txt_col;
    reg        txt_en;
    reg [11:0] txt_color;

    wire [5:0] c16 = pix_x[9:4]; // 0..39 (16 px cell index)
    wire [6:0] c8  = pix_x[9:3]; // 0..79 ( 8 px cell index)

    always @(*) begin
        txt_char  = 7'd32;
        txt_row   = 3'd0;
        txt_col   = 3'd7; // out of 0..4 => blank
        txt_en    = 1'b0;
        txt_color = COL_WHITE;

        // ----- Zone A: Top HUD Line 1 (2x scale, y = 8..21, 16 px pitch) -----
        if ((pix_y >= 10'd8) && (pix_y < 10'd22)) begin
            if ((pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = (pix_y - 10'd8) >> 1;
                txt_col = pix_x[3:1] - 3'd1;

                // Left: Screen Phase (cols 1..9)
                if ((c16 >= 6'd1) && (c16 <= 6'd9)) begin
                    txt_color = COL_CYAN;
                    case (r_screen)
                        SCR_MENU: case (c16)
                            6'd1: txt_char = "M"; 6'd2: txt_char = "E"; 6'd3: txt_char = "N"; 6'd4: txt_char = "U";
                            default: txt_char = " ";
                        endcase
                        SCR_PLACEMENT: case (c16)
                            6'd1: txt_char = "P"; 6'd2: txt_char = "L"; 6'd3: txt_char = "A"; 6'd4: txt_char = "C";
                            6'd5: txt_char = "E"; 6'd6: txt_char = "M"; 6'd7: txt_char = "E"; 6'd8: txt_char = "N";
                            6'd9: txt_char = "T"; default: txt_char = " ";
                        endcase
                        SCR_BATTLE: case (c16)
                            6'd1: txt_char = "B"; 6'd2: txt_char = "A"; 6'd3: txt_char = "T";
                            6'd4: txt_char = "T"; 6'd5: txt_char = "L"; 6'd6: txt_char = "E";
                            default: txt_char = " ";
                        endcase
                        SCR_VICTORY: begin
                            txt_color = COL_AMBER;
                            case (c16)
                                6'd1: txt_char = "V"; 6'd2: txt_char = "I"; 6'd3: txt_char = "C"; 6'd4: txt_char = "T";
                                6'd5: txt_char = "O"; 6'd6: txt_char = "R"; 6'd7: txt_char = "Y"; 6'd8: txt_char = "!";
                                default: txt_char = " ";
                            endcase
                        end
                        default: txt_char = " ";
                    endcase
                end
                // Center: Turn / Mode / Winner (cols 15..24)
                else if ((c16 >= 6'd15) && (c16 <= 6'd24)) begin
                    case (r_screen)
                        SCR_MENU: begin
                            txt_color = COL_WHITE;
                            if (r_round_lim_en) begin
                                case (c16)
                                    6'd15: txt_char = "T"; 6'd16: txt_char = "I"; 6'd17: txt_char = "M";
                                    6'd18: txt_char = "E"; 6'd19: txt_char = "D"; 6'd20: txt_char = " ";
                                    6'd21: txt_char = "1"; 6'd22: txt_char = "5"; 6'd23: txt_char = "R";
                                    default: txt_char = " ";
                                endcase
                            end else begin
                                case (c16)
                                    6'd15: txt_char = "U"; 6'd16: txt_char = "N"; 6'd17: txt_char = "L";
                                    6'd18: txt_char = "I"; 6'd19: txt_char = "M"; 6'd20: txt_char = "I";
                                    6'd21: txt_char = "T"; 6'd22: txt_char = "E"; 6'd23: txt_char = "D";
                                    default: txt_char = " ";
                                endcase
                            end
                        end
                        SCR_PLACEMENT: begin
                            txt_color = COL_GREEN;
                            case (c16)
                                6'd15: txt_char = "1"; 6'd16: txt_char = ":";
                                6'd17: txt_char = r_p1_ready ? "O" : ".";
                                6'd18: txt_char = r_p1_ready ? "K" : ".";
                                6'd20: txt_char = "2"; 6'd21: txt_char = ":";
                                6'd22: txt_char = r_p2_ready ? "O" : ".";
                                6'd23: txt_char = r_p2_ready ? "K" : ".";
                                default: txt_char = " ";
                            endcase
                        end
                        SCR_BATTLE: begin
                            txt_color = (r_turn == TURN_P1) ? COL_CYAN : COL_AMBER;
                            case (c16)
                                6'd16: txt_char = "P";
                                6'd17: txt_char = (r_turn == TURN_P1) ? "1" : ((r_turn == TURN_P2) ? "2" : "-");
                                6'd19: txt_char = "T"; 6'd20: txt_char = "U"; 6'd21: txt_char = "R"; 6'd22: txt_char = "N";
                                default: txt_char = " ";
                            endcase
                        end
                        SCR_VICTORY: begin
                            txt_color = COL_AMBER;
                            if (r_winner == WIN_DRAW) begin
                                case (c16)
                                    6'd17: txt_char = "D"; 6'd18: txt_char = "R"; 6'd19: txt_char = "A";
                                    6'd20: txt_char = "W"; 6'd21: txt_char = "!"; default: txt_char = " ";
                                endcase
                            end else begin
                                case (c16)
                                    6'd16: txt_char = "P";
                                    6'd17: txt_char = (r_winner == WIN_P1) ? "1" : "2";
                                    6'd19: txt_char = "W"; 6'd20: txt_char = "I"; 6'd21: txt_char = "N";
                                    6'd22: txt_char = "S"; 6'd23: txt_char = "!"; default: txt_char = " ";
                                endcase
                            end
                        end
                        default: txt_char = " ";
                    endcase
                end
                // Right: Rounds Left (cols 32..38)
                else if ((c16 >= 6'd32) && (c16 <= 6'd38)) begin
                    txt_color = COL_WHITE;
                    if (r_round_lim_en) begin
                        case (c16)
                            6'd32: txt_char = "R"; 6'd33: txt_char = "N"; 6'd34: txt_char = "D"; 6'd35: txt_char = ":";
                            6'd36: txt_char = dig_char(rnd_tens);
                            6'd37: txt_char = dig_char(rnd_ones);
                            default: txt_char = " ";
                        endcase
                    end else begin
                        case (c16)
                            6'd33: txt_char = "U"; 6'd34: txt_char = "N"; 6'd35: txt_char = "L";
                            6'd36: txt_char = "I"; 6'd37: txt_char = "M";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
        end

        // ----- Zone B: Top HUD Line 2 (1x scale, y = 34..40, 8 px pitch) -----
        else if ((pix_y >= 10'd34) && (pix_y < 10'd41)) begin
            if ((pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd34;
                txt_col = pix_x[2:0] - 3'd1;

                // Left: P1 HP:X/7 + FROZEN
                if ((c8 >= 7'd2) && (c8 <= 7'd22)) begin
                    txt_color = (c8 >= 7'd13) ? COL_FREEZE : COL_CYAN;
                    case (c8)
                        7'd2: txt_char = "P"; 7'd3: txt_char = "1"; 7'd5: txt_char = "H"; 7'd6: txt_char = "P";
                        7'd7: txt_char = ":"; 7'd8: txt_char = dig_char({1'b0, r_p1_hp});
                        7'd9: txt_char = "/"; 7'd10: txt_char = "7";
                        7'd13: txt_char = r_freeze_p1 ? "F" : " ";
                        7'd14: txt_char = r_freeze_p1 ? "R" : " ";
                        7'd15: txt_char = r_freeze_p1 ? "O" : " ";
                        7'd16: txt_char = r_freeze_p1 ? "Z" : " ";
                        7'd17: txt_char = r_freeze_p1 ? "E" : " ";
                        7'd18: txt_char = r_freeze_p1 ? "N" : " ";
                        default: txt_char = " ";
                    endcase
                end
                // Center: Link Status (cols 32..48)
                else if ((c8 >= 7'd32) && (c8 <= 7'd48)) begin
                    if (VIEW_MASTER) begin
                        txt_color = (c8 <= 7'd37) ? COL_WHITE :
                                    ((c8 <= 7'd42) ? (r_link_ok_p1 ? COL_GREEN : COL_RED) :
                                                     (r_link_ok_p2 ? COL_GREEN : COL_RED));
                        case (c8)
                            7'd32: txt_char = "M"; 7'd33: txt_char = "S"; 7'd34: txt_char = "T"; 7'd35: txt_char = "R";
                            7'd38: txt_char = "1"; 7'd39: txt_char = ":";
                            7'd40: txt_char = r_link_ok_p1 ? "O" : "-";
                            7'd41: txt_char = r_link_ok_p1 ? "K" : "-";
                            7'd44: txt_char = "2"; 7'd45: txt_char = ":";
                            7'd46: txt_char = r_link_ok_p2 ? "O" : "-";
                            7'd47: txt_char = r_link_ok_p2 ? "K" : "-";
                            default: txt_char = " ";
                        endcase
                    end else begin
                        txt_color = (c8 <= 7'd36) ? COL_WHITE : (r_link_ok_p1 ? COL_GREEN : COL_RED);
                        case (c8)
                            7'd34: txt_char = "P"; 7'd35: txt_char = IS_P2 ? "2" : "1";
                            7'd38: txt_char = "L"; 7'd39: txt_char = "I"; 7'd40: txt_char = "N"; 7'd41: txt_char = "K";
                            7'd42: txt_char = ":";
                            7'd43: txt_char = r_link_ok_p1 ? "O" : "L";
                            7'd44: txt_char = r_link_ok_p1 ? "K" : "O";
                            7'd45: txt_char = r_link_ok_p1 ? " " : "S";
                            7'd46: txt_char = r_link_ok_p1 ? " " : "T";
                            default: txt_char = " ";
                        endcase
                    end
                end
                // Right: P2 HP:X/7 + FROZEN
                else if ((c8 >= 7'd58) && (c8 <= 7'd77)) begin
                    txt_color = (c8 >= 7'd69) ? COL_FREEZE : COL_AMBER;
                    case (c8)
                        7'd58: txt_char = "P"; 7'd59: txt_char = "2"; 7'd61: txt_char = "H"; 7'd62: txt_char = "P";
                        7'd63: txt_char = ":"; 7'd64: txt_char = dig_char({1'b0, r_p2_hp});
                        7'd65: txt_char = "/"; 7'd66: txt_char = "7";
                        7'd69: txt_char = r_freeze_p2 ? "F" : " ";
                        7'd70: txt_char = r_freeze_p2 ? "R" : " ";
                        7'd71: txt_char = r_freeze_p2 ? "O" : " ";
                        7'd72: txt_char = r_freeze_p2 ? "Z" : " ";
                        7'd73: txt_char = r_freeze_p2 ? "E" : " ";
                        7'd74: txt_char = r_freeze_p2 ? "N" : " ";
                        default: txt_char = " ";
                    endcase
                end
            end
        end

        // ----- Zone C: Column Labels A..N (y = 66..72, centered over 32 px columns) -----
        else if ((pix_y >= 10'd66) && (pix_y < 10'd73) && (pix_x >= GRID_X0) && (pix_x < GRID_X1)) begin
            if ((loc_x >= 5'd13) && (loc_x <= 5'd17)) begin
                txt_en    = 1'b1;
                txt_row   = pix_y - 10'd66;
                txt_col   = loc_x - 5'd13;
                txt_char  = 7'd65 + {3'd0, tile_col}; // 'A'..'N'
                txt_color = (tile_col < 4'd7) ? COL_CYAN : COL_AMBER;
            end
        end

        // ----- Zone D: Row Labels 1..8 (left x=76..80 & right x=558..562) -----
        else if ((pix_y >= GRID_Y0) && (pix_y < GRID_Y1) && (loc_y >= 5'd12) && (loc_y <= 5'd18)) begin
            if ((pix_x >= 10'd76) && (pix_x <= 10'd80)) begin
                txt_en    = 1'b1;
                txt_row   = loc_y - 5'd12;
                txt_col   = pix_x - 10'd76;
                txt_char  = 7'd49 + {4'd0, tile_row}; // '1'..'8'
                txt_color = COL_CYAN;
            end else if ((pix_x >= 10'd558) && (pix_x <= 10'd562)) begin
                txt_en    = 1'b1;
                txt_row   = loc_y - 5'd12;
                txt_col   = pix_x - 10'd558;
                txt_char  = 7'd49 + {4'd0, tile_row}; // '1'..'8'
                txt_color = COL_AMBER;
            end
        end

        // ----- Zone E: Bottom Bar (Master Skill Cards OR Slave Event Banner) -----
        else if (VIEW_MASTER) begin
            // Master Slot 1 / Slot 2 header (1x, y = 358..364)
            if ((pix_y >= 10'd358) && (pix_y < 10'd365) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en    = 1'b1;
                txt_row   = pix_y - 10'd358;
                txt_col   = pix_x[2:0] - 3'd1;
                txt_color = COL_GRAY;
                if ((c8 >= 7'd6) && (c8 <= 7'd15)) begin
                    case (c8)
                        7'd6: txt_char = "["; 7'd7: txt_char = "1"; 7'd8: txt_char = "]";
                        7'd10: txt_char = "S"; 7'd11: txt_char = "L"; 7'd12: txt_char = "O";
                        7'd13: txt_char = "T"; 7'd14: txt_char = " "; 7'd15: txt_char = "1";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd30) && (c8 <= 7'd39)) begin
                    case (c8)
                        7'd30: txt_char = "["; 7'd31: txt_char = "2"; 7'd32: txt_char = "]";
                        7'd34: txt_char = "S"; 7'd35: txt_char = "L"; 7'd36: txt_char = "O";
                        7'd37: txt_char = "T"; 7'd38: txt_char = " "; 7'd39: txt_char = "2";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd56) && (c8 <= 7'd70)) begin
                    txt_color = COL_WHITE;
                    case (c8)
                        7'd56: txt_char = "C"; 7'd57: txt_char = "H"; 7'd58: txt_char = "A";
                        7'd59: txt_char = "R"; 7'd60: txt_char = "G"; 7'd61: txt_char = "E";
                        7'd62: txt_char = ":";
                        7'd64: txt_char = ((r_slot0 != SKILL_EMPTY) && (r_slot1 != SKILL_EMPTY)) ? "F" : (r_charge_cnt ? "1" : "0");
                        7'd65: txt_char = ((r_slot0 != SKILL_EMPTY) && (r_slot1 != SKILL_EMPTY)) ? "U" : "/";
                        7'd66: txt_char = ((r_slot0 != SKILL_EMPTY) && (r_slot1 != SKILL_EMPTY)) ? "L" : "2";
                        7'd67: txt_char = ((r_slot0 != SKILL_EMPTY) && (r_slot1 != SKILL_EMPTY)) ? "L" : " ";
                        default: txt_char = " ";
                    endcase
                end
            end
            // Master Skill Card Names (2x scale, y = 382..395)
            else if ((pix_y >= 10'd382) && (pix_y < 10'd396) && (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = (pix_y - 10'd382) >> 1;
                txt_col = pix_x[3:1] - 3'd1;
                if ((c16 >= 6'd3) && (c16 <= 6'd10)) begin
                    txt_char  = skill_char(r_slot0, c16 - 6'd3);
                    txt_color = skill_color(r_slot0);
                end else if ((c16 >= 6'd15) && (c16 <= 6'd22)) begin
                    txt_char  = skill_char(r_slot1, c16 - 6'd15);
                    txt_color = skill_color(r_slot1);
                end
            end
            // Master Keybind Legend (1x scale, y = 450..456)
            else if ((pix_y >= 10'd450) && (pix_y < 10'd457) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en    = 1'b1;
                txt_row   = pix_y - 10'd450;
                txt_col   = pix_x[2:0] - 3'd1;
                txt_color = COL_GRAY;
                case (c8)
                    7'd12: txt_char = "E"; 7'd13: txt_char = "N"; 7'd14: txt_char = "T"; 7'd15: txt_char = "E"; 7'd16: txt_char = "R";
                    7'd17: txt_char = ":"; 7'd18: txt_char = "S"; 7'd19: txt_char = "T"; 7'd20: txt_char = "A"; 7'd21: txt_char = "R"; 7'd22: txt_char = "T";
                    7'd25: txt_char = "M"; 7'd26: txt_char = ":"; 7'd27: txt_char = "M"; 7'd28: txt_char = "O"; 7'd29: txt_char = "D"; 7'd30: txt_char = "E";
                    7'd33: txt_char = "1"; 7'd34: txt_char = "/"; 7'd35: txt_char = "2"; 7'd36: txt_char = ":";
                    7'd37: txt_char = "C"; 7'd38: txt_char = "A"; 7'd39: txt_char = "S"; 7'd40: txt_char = "T";
                    7'd43: txt_char = "E"; 7'd44: txt_char = "S"; 7'd45: txt_char = "C"; 7'd46: txt_char = ":";
                    7'd47: txt_char = "R"; 7'd48: txt_char = "E"; 7'd49: txt_char = "S"; 7'd50: txt_char = "E"; 7'd51: txt_char = "T";
                    default: txt_char = " ";
                endcase
            end
        end else begin
            // Slave Event Banner / Status Text (2x scale, y = 376..389)
            if ((pix_y >= 10'd376) && (pix_y < 10'd390) && (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = (pix_y - 10'd376) >> 1;
                txt_col = pix_x[3:1] - 3'd1;
                if (!r_link_ok_p1) begin
                    txt_color = COL_RED;
                    case (c16)
                        6'd10: txt_char = "L"; 6'd11: txt_char = "I"; 6'd12: txt_char = "N"; 6'd13: txt_char = "K";
                        6'd15: txt_char = "L"; 6'd16: txt_char = "O"; 6'd17: txt_char = "S"; 6'd18: txt_char = "T";
                        6'd20: txt_char = "-"; 6'd22: txt_char = "F"; 6'd23: txt_char = "R"; 6'd24: txt_char = "O";
                        6'd25: txt_char = "Z"; 6'd26: txt_char = "E"; 6'd27: txt_char = "N";
                        default: txt_char = " ";
                    endcase
                end else if (r_banner_active) begin
                    case (r_banner_skill)
                        LAST_SHOVE: begin
                            txt_color = COL_AMBER;
                            case (c16)
                                6'd10: txt_char = "S"; 6'd11: txt_char = "H"; 6'd12: txt_char = "O"; 6'd13: txt_char = "V";
                                6'd14: txt_char = "E"; 6'd15: txt_char = "!"; 6'd17: txt_char = "S"; 6'd18: txt_char = "H";
                                6'd19: txt_char = "I"; 6'd20: txt_char = "P"; 6'd21: txt_char = "S"; 6'd23: txt_char = "M";
                                6'd24: txt_char = "O"; 6'd25: txt_char = "V"; 6'd26: txt_char = "E"; 6'd27: txt_char = "D";
                                6'd28: txt_char = "!"; default: txt_char = " ";
                            endcase
                        end
                        LAST_FREEZE: begin
                            txt_color = COL_FREEZE;
                            case (c16)
                                6'd10: txt_char = "F"; 6'd11: txt_char = "R"; 6'd12: txt_char = "E"; 6'd13: txt_char = "E";
                                6'd14: txt_char = "Z"; 6'd15: txt_char = "E"; 6'd16: txt_char = "!"; 6'd18: txt_char = "T";
                                6'd19: txt_char = "U"; 6'd20: txt_char = "R"; 6'd21: txt_char = "N"; 6'd23: txt_char = "S";
                                6'd24: txt_char = "K"; 6'd25: txt_char = "I"; 6'd26: txt_char = "P"; 6'd27: txt_char = "!";
                                default: txt_char = " ";
                            endcase
                        end
                        LAST_RECOVERY: begin
                            txt_color = COL_GREEN;
                            case (c16)
                                6'd10: txt_char = "R"; 6'd11: txt_char = "E"; 6'd12: txt_char = "C"; 6'd13: txt_char = "O";
                                6'd14: txt_char = "V"; 6'd15: txt_char = "E"; 6'd16: txt_char = "R"; 6'd17: txt_char = "Y";
                                6'd18: txt_char = "!"; 6'd20: txt_char = "H"; 6'd21: txt_char = "E"; 6'd22: txt_char = "A";
                                6'd23: txt_char = "L"; 6'd24: txt_char = "E"; 6'd25: txt_char = "D"; 6'd26: txt_char = "!";
                                default: txt_char = " ";
                            endcase
                        end
                        default: begin
                            txt_color = COL_SONAR_DET;
                            case (c16)
                                6'd10: txt_char = "S"; 6'd11: txt_char = "O"; 6'd12: txt_char = "N"; 6'd13: txt_char = "A";
                                6'd14: txt_char = "R"; 6'd15: txt_char = "!"; 6'd17: txt_char = "2"; 6'd18: txt_char = "X";
                                6'd19: txt_char = "2"; 6'd21: txt_char = "S"; 6'd22: txt_char = "C"; 6'd23: txt_char = "A";
                                6'd24: txt_char = "N"; 6'd25: txt_char = "!"; default: txt_char = " ";
                            endcase
                        end
                    endcase
                end else if (r_screen == SCR_PLACEMENT) begin
                    txt_color = r_local_ready ? COL_GREEN : COL_CYAN;
                    if (r_local_ready) begin
                        case (c16)
                            6'd14: txt_char = "R"; 6'd15: txt_char = "E"; 6'd16: txt_char = "A";
                            6'd17: txt_char = "D"; 6'd18: txt_char = "Y"; 6'd19: txt_char = " ";
                            6'd20: txt_char = "-"; 6'd22: txt_char = "W"; 6'd23: txt_char = "A";
                            6'd24: txt_char = "I"; 6'd25: txt_char = "T"; default: txt_char = " ";
                        endcase
                    end else begin
                        case (c16)
                            6'd12: txt_char = "P"; 6'd13: txt_char = "L"; 6'd14: txt_char = "A"; 6'd15: txt_char = "C";
                            6'd16: txt_char = "E"; 6'd18: txt_char = "S"; 6'd19: txt_char = "H"; 6'd20: txt_char = "I";
                            6'd21: txt_char = "P"; 6'd22: txt_char = "S"; 6'd24: txt_char = "[";
                            6'd25: txt_char = (r_sel_ship == SHIP_BB) ? "B" : ((r_sel_ship == SHIP_CR) ? "C" : "P");
                            6'd26: txt_char = (r_sel_ship == SHIP_BB) ? "B" : ((r_sel_ship == SHIP_CR) ? "R" : "B");
                            6'd27: txt_char = "]"; default: txt_char = " ";
                        endcase
                    end
                end else if (r_screen == SCR_BATTLE) begin
                    if ((IS_P2 && (r_turn == TURN_P2)) || (!IS_P2 && (r_turn == TURN_P1))) begin
                        txt_color = COL_RETICLE;
                        case (c16)
                            6'd12: txt_char = "Y"; 6'd13: txt_char = "O"; 6'd14: txt_char = "U"; 6'd15: txt_char = "R";
                            6'd17: txt_char = "T"; 6'd18: txt_char = "U"; 6'd19: txt_char = "R"; 6'd20: txt_char = "N";
                            6'd22: txt_char = "-"; 6'd24: txt_char = "F"; 6'd25: txt_char = "I"; 6'd26: txt_char = "R";
                            6'd27: txt_char = "E"; 6'd28: txt_char = "!"; default: txt_char = " ";
                        endcase
                    end else begin
                        txt_color = COL_GRAY;
                        case (c16)
                            6'd12: txt_char = "E"; 6'd13: txt_char = "N"; 6'd14: txt_char = "E"; 6'd15: txt_char = "M";
                            6'd16: txt_char = "Y"; 6'd18: txt_char = "T"; 6'd19: txt_char = "U"; 6'd20: txt_char = "R";
                            6'd21: txt_char = "N"; 6'd22: txt_char = "."; 6'd23: txt_char = "."; 6'd24: txt_char = ".";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
            // Slave Keybind Legend (1x scale, y = 450..456)
            else if ((pix_y >= 10'd450) && (pix_y < 10'd457) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en    = 1'b1;
                txt_row   = pix_y - 10'd450;
                txt_col   = pix_x[2:0] - 3'd1;
                txt_color = COL_GRAY;
                case (c8)
                    7'd10: txt_char = "W"; 7'd11: txt_char = "A"; 7'd12: txt_char = "S"; 7'd13: txt_char = "D";
                    7'd14: txt_char = ":"; 7'd15: txt_char = "M"; 7'd16: txt_char = "O"; 7'd17: txt_char = "V"; 7'd18: txt_char = "E";
                    7'd21: txt_char = "1"; 7'd22: txt_char = "-"; 7'd23: txt_char = "3"; 7'd24: txt_char = "/";
                    7'd25: txt_char = "T"; 7'd26: txt_char = "A"; 7'd27: txt_char = "B"; 7'd28: txt_char = ":";
                    7'd29: txt_char = "S"; 7'd30: txt_char = "H"; 7'd31: txt_char = "I"; 7'd32: txt_char = "P";
                    7'd35: txt_char = "R"; 7'd36: txt_char = ":"; 7'd37: txt_char = "R"; 7'd38: txt_char = "O"; 7'd39: txt_char = "T";
                    7'd42: txt_char = "S"; 7'd43: txt_char = "P"; 7'd44: txt_char = "A"; 7'd45: txt_char = "C"; 7'd46: txt_char = "E";
                    7'd47: txt_char = ":"; 7'd48: txt_char = "O"; 7'd49: txt_char = "K"; 7'd50: txt_char = "/";
                    7'd51: txt_char = "F"; 7'd52: txt_char = "I"; 7'd53: txt_char = "R"; 7'd54: txt_char = "E";
                    default: txt_char = " ";
                endcase
            end
        end
    end

    wire font_px;
    font_5x7 u_font (
        .ascii (txt_char),
        .row   (txt_row),
        .col   (txt_col),
        .pixel (font_px)
    );
    wire txt_on = txt_en && font_px;

    // -------------------------------------------------------------------------
    // 7. HUD HP Pip Bars & Bottom Card/Banner Boxes (pure bit-shift geometry)
    // -------------------------------------------------------------------------
    // P1 HP bar: 7 pips at x = 16..127 (each 16 px wide: fill [0..11], gap [12..15]), y = 46..55
    wire in_p1_hp_bar = (pix_y >= 10'd46) && (pix_y < 10'd56) &&
                        (pix_x >= 10'd16) && (pix_x < 10'd128) && (pix_x[3:0] < 4'd12);
    wire [2:0] p1_pip_idx = (pix_x - 10'd16) >> 4; // 0..6
    wire p1_pip_lit = ({1'b0, p1_pip_idx} < {1'b0, r_p1_hp});

    // P2 HP bar: 7 pips at x = 464..575 (each 16 px wide), y = 46..55
    wire in_p2_hp_bar = (pix_y >= 10'd46) && (pix_y < 10'd56) &&
                        (pix_x >= 10'd464) && (pix_x < 10'd576) && (pix_x[3:0] < 4'd12);
    wire [2:0] p2_pip_idx = (pix_x - 10'd464) >> 4; // 0..6
    wire p2_pip_lit = ({1'b0, p2_pip_idx} < {1'b0, r_p2_hp});

    // Master Card Slot Boxes & Charge Progress Bar
    wire in_card0 = VIEW_MASTER && (pix_x >= 10'd32)  && (pix_x < 10'd208) && (pix_y >= 10'd350) && (pix_y < 10'd422);
    wire bd_card0 = in_card0 && ((pix_x < 10'd34) || (pix_x >= 10'd206) || (pix_y < 10'd352) || (pix_y >= 10'd420));

    wire in_card1 = VIEW_MASTER && (pix_x >= 10'd224) && (pix_x < 10'd400) && (pix_y >= 10'd350) && (pix_y < 10'd422);
    wire bd_card1 = in_card1 && ((pix_x < 10'd226) || (pix_x >= 10'd398) || (pix_y < 10'd352) || (pix_y >= 10'd420));

    wire in_chg_box = VIEW_MASTER && (pix_x >= 10'd432) && (pix_x < 10'd608) && (pix_y >= 10'd350) && (pix_y < 10'd422);
    wire bd_chg_box = in_chg_box && ((pix_x < 10'd434) || (pix_x >= 10'd606) || (pix_y < 10'd352) || (pix_y >= 10'd420));
    wire in_chg_p0  = VIEW_MASTER && (pix_x >= 10'd452) && (pix_x < 10'd512) && (pix_y >= 10'd382) && (pix_y < 10'd404);
    wire in_chg_p1  = VIEW_MASTER && (pix_x >= 10'd528) && (pix_x < 10'd588) && (pix_y >= 10'd382) && (pix_y < 10'd404);
    wire slots_full = (r_slot0 != SKILL_EMPTY) && (r_slot1 != SKILL_EMPTY);

    // Slave Banner Box
    wire in_s_ban = !VIEW_MASTER && (pix_x >= 10'd64) && (pix_x < 10'd576) && (pix_y >= 10'd356) && (pix_y < 10'd412);
    wire bd_s_ban = in_s_ban && ((pix_x < 10'd66) || (pix_x >= 10'd574) || (pix_y < 10'd358) || (pix_y >= 10'd410));

    // Freeze side strips beside P1 (x=88..93) and P2 (x=546..551)
    wire on_frz_p1_strip = r_freeze_p1 && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) &&
                           (pix_x >= 10'd88) && (pix_x < 10'd94);
    wire on_frz_p2_strip = r_freeze_p2 && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) &&
                           (pix_x >= 10'd546) && (pix_x < 10'd552);

    // -------------------------------------------------------------------------
    // 8. Final Pixel Color Compositor & 1-Cycle Registered Output
    // -------------------------------------------------------------------------
    reg [11:0] rgb_comb;

    always @(*) begin
        rgb_comb = COL_BG_MARGIN;

        if (pix_y < GRID_Y0) begin
            // Top HUD bar
            rgb_comb = COL_BG_HUD;
            if (pix_y >= 10'd78) begin
                rgb_comb = COL_BORDER_UI;
            end else if (in_p1_hp_bar) begin
                rgb_comb = p1_pip_lit ? COL_GREEN : 12'h311;
            end else if (in_p2_hp_bar) begin
                rgb_comb = p2_pip_lit ? COL_GREEN : 12'h311;
            end
        end else if (pix_y >= GRID_Y1) begin
            // Bottom bar
            rgb_comb = COL_BG_HUD;
            if (pix_y <= 10'd337) begin
                rgb_comb = COL_BORDER_UI;
            end else if (bd_card0) begin
                rgb_comb = skill_color(r_slot0);
            end else if (in_card0) begin
                rgb_comb = (r_slot0 == SKILL_EMPTY) ? COL_CARD_EMPTY : COL_CARD_BG;
            end else if (bd_card1) begin
                rgb_comb = skill_color(r_slot1);
            end else if (in_card1) begin
                rgb_comb = (r_slot1 == SKILL_EMPTY) ? COL_CARD_EMPTY : COL_CARD_BG;
            end else if (bd_chg_box) begin
                rgb_comb = COL_BORDER_UI;
            end else if (in_chg_p0) begin
                rgb_comb = (slots_full || r_charge_cnt) ? COL_CYAN : 12'h223;
            end else if (in_chg_p1) begin
                rgb_comb = slots_full ? COL_AMBER : 12'h223;
            end else if (in_chg_box) begin
                rgb_comb = COL_CARD_EMPTY;
            end else if (bd_s_ban) begin
                rgb_comb = !r_link_ok_p1 ? COL_RED :
                           (r_banner_active ? skill_color({1'b0, r_banner_skill} + 3'd1) : COL_BORDER_UI);
            end else if (in_s_ban) begin
                rgb_comb = !r_link_ok_p1 ? 12'h300 : (r_banner_active ? COL_CARD_BG : COL_CARD_EMPTY);
            end
        end else if (in_grid) begin
            // 14x8 Battlefield layer priority (bottom -> top):
            // Water -> Grid lines -> Ship hull -> Shot markers -> Sonar 2x2 -> Reticle -> G|H Divider
            rgb_comb = ((tile_col[0] ^ tile_row[0]) ? COL_WATER_A : COL_WATER_B);

            if (on_grid_ln) begin
                rgb_comb = COL_GRID;
            end

            if (tile_has_ship) begin
                if (ship_sel_bd) begin
                    rgb_comb = COL_RETICLE;
                end else if (ship_box) begin
                    if (!tile_ship_alive) begin
                        rgb_comb = ship_bevel ? COL_SHIP_DARK : COL_SHIP_SUNK;
                    end else if (tile_ship_seg_dmg) begin
                        rgb_comb = ship_bevel ? 12'hF84 : COL_SHIP_DMG;
                    end else begin
                        rgb_comb = ship_bevel ? COL_SHIP_HI : COL_SHIP_OK;
                    end
                end
            end

            if ((cur_mark == MARK_MISS) && miss_dot) begin
                rgb_comb = COL_MARK_MISS;
            end else if ((cur_mark == MARK_HIT) && hit_cross) begin
                rgb_comb = COL_MARK_HIT;
            end

            if (on_snr1_bd) begin
                rgb_comb = r_snr_p1_det ? ((pix_x[2] ^ pix_y[2]) ? COL_SONAR_DET : COL_SONAR_DET2) : COL_SONAR_CLR;
            end
            if (on_snr2_bd) begin
                rgb_comb = r_snr_p2_det ? ((pix_x[2] ^ pix_y[2]) ? COL_SONAR_DET : COL_SONAR_DET2) : COL_SONAR_CLR;
            end

            if (aim_border) begin
                rgb_comb = COL_RETICLE;
            end

            if (on_divider) begin
                rgb_comb = COL_DIVIDER;
            end
        end else begin
            // Left/Right side margins
            rgb_comb = COL_BG_MARGIN;
            if (on_frz_p1_strip || on_frz_p2_strip) begin
                rgb_comb = COL_FREEZE;
            end
        end

        // Crisp bitmap text sits on top of HUD / Margin / Bottom bar backgrounds
        if (txt_on) begin
            rgb_comb = txt_color;
        end
    end

    always @(posedge clk_pix) begin
        if (!rst_n) begin
            vga_hs <= 1'b1;
            vga_vs <= 1'b1;
            vga_r  <= 4'h0;
            vga_g  <= 4'h0;
            vga_b  <= 4'h0;
        end else begin
            vga_hs <= hsync_in;
            vga_vs <= vsync_in;
            if (video_active) begin
                vga_r <= rgb_comb[11:8];
                vga_g <= rgb_comb[7:4];
                vga_b <= rgb_comb[3:0];
            end else begin
                // Mandatory VGA blanking black level
                vga_r <= 4'h0;
                vga_g <= 4'h0;
                vga_b <= 4'h0;
            end
        end
    end

endmodule
