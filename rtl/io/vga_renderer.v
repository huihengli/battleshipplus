`timescale 1ns / 1ps

// module: vga_renderer
// purpose: 640x480 @ 60 Hz 12-bit RGB444 top-level VGA graphics compositor for BattleshipPlus (Group O).
//          supports both Master global view (VIEW_MASTER=1) and Slave private fog-of-war view
//          (VIEW_MASTER=0, IS_P2=0/1).
//          modular graphics pipeline:
//            - VBLANK state snapshot (100 MHz -> 25 MHz phase-aligned MMCM transfer, zero tearing)
//            - vga_info_bar + sprite_rom : ES2E3 100 px Info Bar (y = 0..99) with Group O colors,
//              student IDs (5707231, 5588504, 5697826), 3 animated multi-color bitmap ROM sprites,
//              60 Hz rotating radar scope, and live synchronized fleet HP & match status
//            - 32x32 power-of-2 battlefield grid decoder + 6x ship_geom multi-tile warship hulls
//            - vga_hud_text + shared font_5x7 : grid coordinates, menu/victory overlays, ship tags,
//              Master global skill cards & Slave placement/event banners
//            - SW[2] CRT scanline filter + 1-cycle registered VGA output pipeline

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

    // Visual feature toggles & QoL feedback from board logic
    input  wire         crt_mode,        // SW[2]: retro CRT naval radar scanlines
    input  wire         easter_egg,      // SW[3]: Group O ES2E3 telemetry crest
    input  wire         place_err_flash, // Slave: flashes selected ship red on blocked move/rotate
    input  wire         hit_flash,       // Brief impact pulse on fresh ship hit

    // Registered VGA outputs (1-cycle pipelined)
    output reg          vga_hs,
    output reg          vga_vs,
    output reg  [3:0]   vga_r,
    output reg  [3:0]   vga_g,
    output reg  [3:0]   vga_b
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // 1. Vertical-blanking state snapshot + 60 Hz animation frame counter
    // -------------------------------------------------------------------------
    reg         snap_init;
    reg         vblank_prev;
    reg [7:0]   anim_frame;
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
    reg         r_crt_mode, r_easter_egg;
    reg         r_place_err_flash, r_hit_flash;

    wire in_vblank = (pix_y >= 10'd480);

    always @(posedge clk_pix) begin
        if (!rst_n) begin
            snap_init         <= 1'b0;
            vblank_prev       <= 1'b0;
            anim_frame        <= 8'd0;
            r_ships_flat      <= 72'd0;
            r_ships_alive     <= 6'd0;
            r_ships_visible   <= 6'd0;
            r_shot_marks      <= 224'd0;
            r_screen          <= SCR_MENU;
            r_turn            <= TURN_NONE;
            r_winner          <= WIN_NONE;
            r_round_lim_en    <= 1'b1;
            r_rounds_left     <= DEFAULT_ROUNDS;
            r_p1_ready        <= 1'b0;
            r_p2_ready        <= 1'b0;
            r_freeze_p1       <= 1'b0;
            r_freeze_p2       <= 1'b0;
            r_p1_hp           <= FLEET_MAX_HP;
            r_p2_hp           <= FLEET_MAX_HP;
            r_slot0           <= SKILL_EMPTY;
            r_slot1           <= SKILL_EMPTY;
            r_charge_cnt      <= 1'b0;
            r_sonar_ttl       <= 2'd0;
            r_snr_p1_v        <= 1'b0;
            r_snr_p1_c        <= 4'd7;
            r_snr_p1_r        <= 3'd0;
            r_snr_p1_det      <= 1'b0;
            r_snr_p2_v        <= 1'b0;
            r_snr_p2_c        <= 4'd0;
            r_snr_p2_r        <= 3'd0;
            r_snr_p2_det      <= 1'b0;
            r_sel_ship        <= SHIP_BB;
            r_local_ready     <= 1'b0;
            r_aim_col         <= 4'd10;
            r_aim_row         <= 3'd3;
            r_banner_active   <= 1'b0;
            r_banner_skill    <= LAST_SHOVE;
            r_link_ok_p1      <= 1'b0;
            r_link_ok_p2      <= 1'b0;
            r_crt_mode        <= 1'b0;
            r_easter_egg      <= 1'b0;
            r_place_err_flash <= 1'b0;
            r_hit_flash       <= 1'b0;
        end else begin
            vblank_prev <= in_vblank;
            if (in_vblank && !vblank_prev) begin
                anim_frame <= anim_frame + 8'd1;
            end

            if (!snap_init || in_vblank) begin
                snap_init         <= 1'b1;
                r_ships_flat      <= ships_flat;
                r_ships_alive     <= ships_alive;
                r_ships_visible   <= ships_visible;
                r_shot_marks      <= shot_marks;
                r_screen          <= screen;
                r_turn            <= turn;
                r_winner          <= winner;
                r_round_lim_en    <= round_limit_en;
                r_rounds_left     <= rounds_left;
                r_p1_ready        <= p1_ready;
                r_p2_ready        <= p2_ready;
                r_freeze_p1       <= freeze_p1;
                r_freeze_p2       <= freeze_p2;
                r_p1_hp           <= p1_hp;
                r_p2_hp           <= p2_hp;
                r_slot0           <= slot0;
                r_slot1           <= slot1;
                r_charge_cnt      <= charge_move_cnt;
                r_sonar_ttl       <= sonar_ttl;
                r_snr_p1_v        <= sonar_p1_valid;
                r_snr_p1_c        <= sonar_p1_col;
                r_snr_p1_r        <= sonar_p1_row;
                r_snr_p1_det      <= sonar_p1_det;
                r_snr_p2_v        <= sonar_p2_valid;
                r_snr_p2_c        <= sonar_p2_col;
                r_snr_p2_r        <= sonar_p2_row;
                r_snr_p2_det      <= sonar_p2_det;
                r_sel_ship        <= sel_ship;
                r_local_ready     <= local_ready;
                r_aim_col         <= aim_col;
                r_aim_row         <= aim_row;
                r_banner_active   <= banner_active;
                r_banner_skill    <= banner_skill;
                r_link_ok_p1      <= link_ok_p1;
                r_link_ok_p2      <= link_ok_p2;
                r_crt_mode        <= crt_mode;
                r_easter_egg      <= easter_egg;
                r_place_err_flash <= place_err_flash;
                r_hit_flash       <= hit_flash;
            end
        end
    end

    // -------------------------------------------------------------------------
    // 2. Group O Battlefield & HUD Color Palette
    // -------------------------------------------------------------------------
    localparam [11:0] COL_BG_HUD     = 12'h012;
    localparam [11:0] COL_BG_MARGIN  = 12'h001;
    localparam [11:0] COL_PANEL_BG   = 12'h012;
    localparam [11:0] COL_PANEL_IN   = 12'h124;
    localparam [11:0] COL_BORDER_UI  = 12'h369;
    localparam [11:0] COL_BORDER_DIM = 12'h235;
    localparam [11:0] COL_WATER_A    = 12'h124;
    localparam [11:0] COL_WATER_B    = 12'h125;
    localparam [11:0] COL_WATER_GLNT = 12'h247;
    localparam [11:0] COL_GRID       = 12'h247;
    localparam [11:0] COL_DIVIDER    = 12'hFFF;

    localparam [11:0] COL_THEME_M    = 12'h95F;
    localparam [11:0] COL_THEME_P1   = 12'h3AF;
    localparam [11:0] COL_THEME_P2   = 12'hF45;
    localparam [11:0] COL_THEME      = VIEW_MASTER ? COL_THEME_M :
                                       (IS_P2 ? COL_THEME_P2 : COL_THEME_P1);

    localparam [11:0] COL_P1_HULL    = 12'h27D;
    localparam [11:0] COL_P1_HI      = 12'h6CF;
    localparam [11:0] COL_P1_DARK    = 12'h137;
    localparam [11:0] COL_P2_HULL    = 12'hC23;
    localparam [11:0] COL_P2_HI      = 12'hF77;
    localparam [11:0] COL_P2_DARK    = 12'h611;

    localparam [11:0] COL_SHIP_DMG   = 12'hF52;
    localparam [11:0] COL_SHIP_DMG_P = 12'hF73;
    localparam [11:0] COL_SHIP_DMG_H = 12'hF94;
    localparam [11:0] COL_SHIP_SUNK  = 12'h811;
    localparam [11:0] COL_SHIP_DARK  = 12'h400;
    localparam [11:0] COL_SHIP_TAG   = 12'h012;

    localparam [11:0] COL_MARK_MISS  = 12'h8EF;
    localparam [11:0] COL_MARK_HIT   = 12'hF22;
    localparam [11:0] COL_RETICLE    = 12'hFF0;

    localparam [11:0] COL_SONAR_DET  = 12'h4F4;
    localparam [11:0] COL_SONAR_DET2 = 12'hFB0;
    localparam [11:0] COL_SONAR_CLR  = 12'h4DF;
    localparam [11:0] COL_FREEZE     = 12'h4DF;

    localparam [11:0] COL_WHITE      = 12'hFFF;
    localparam [11:0] COL_DIM_GRAY   = 12'h567;
    localparam [11:0] COL_GREEN      = 12'h3E5;
    localparam [11:0] COL_GREEN_BG   = 12'h142;
    localparam [11:0] COL_RED        = 12'hF44;
    localparam [11:0] COL_RED_BG     = 12'h311;
    localparam [11:0] COL_AMBER      = 12'hFB3;
    localparam [11:0] COL_CYAN       = 12'h5DF;
    localparam [11:0] COL_CARD_BG    = 12'h124;
    localparam [11:0] COL_CARD_EMPTY = 12'h113;
    localparam [11:0] COL_BTN_SEL_BG = 12'h327;
    localparam [11:0] COL_BTN_SEL_BD = 12'hA7F;

    function [11:0] skill_color;
        input [2:0] sk;
        begin
            case (sk)
                SKILL_SHOVE:    skill_color = COL_AMBER;
                SKILL_FREEZE:   skill_color = COL_FREEZE;
                SKILL_RECOVERY: skill_color = COL_GREEN;
                SKILL_SONAR:    skill_color = COL_SONAR_DET;
                default:        skill_color = COL_DIM_GRAY;
            endcase
        end
    endfunction

    // -------------------------------------------------------------------------
    // 3. Battlefield 32x32 Power-of-2 Grid Decoder (ZERO hardware division)
    //    Info Bar: y = 0..99 (exact 100 px), Col Headers: y = 100..115,
    //    Grid: y = 116..371 (256 px = 8x32), Bottom Bar: y = 372..479 (108 px)
    // -------------------------------------------------------------------------
    localparam [9:0] INFO_H  = 10'd100;
    localparam [9:0] GRID_X0 = 10'd96;
    localparam [9:0] GRID_X1 = 10'd544; // 96 + 14*32
    localparam [9:0] GRID_Y0 = 10'd116;
    localparam [9:0] GRID_Y1 = 10'd372; // 116 + 8*32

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
    // 4. 6-Ship Geometry Query & Tile Ship Resolver
    // -------------------------------------------------------------------------
    wire [5:0]  ship_hit;
    wire [11:0] ship_seg_flat;
    wire [17:0] ship_hm_flat;
    wire [11:0] ship_dir_flat;

    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_vga_ships
            localparam [0:0] G_P2  = (g >= 3) ? 1'b1 : 1'b0;
            localparam [1:0] G_IDX = (g >= 3) ? (g - 3) : g;

            wire [3:0] s_c = r_ships_flat[g*12 + 8 +: 4];
            wire [2:0] s_r = r_ships_flat[g*12 + 5 +: 3];
            wire [1:0] s_d = r_ships_flat[g*12 + 3 +: 2];
            assign ship_hm_flat[g*3 +: 3]  = r_ships_flat[g*12 + 0 +: 3];
            assign ship_dir_flat[g*2 +: 2] = s_d;

            wire [1:0] u_len;
            wire       u_s2, u_ib, q_hit;
            wire [3:0] u_c0, u_c1, u_c2;
            wire [2:0] u_r0, u_r1, u_r2;
            wire [1:0] q_seg;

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
                .qry_seg   (q_seg)
            );

            assign ship_seg_flat[g*2 +: 2] = q_seg;
            assign ship_hit[g] = in_grid && (r_screen != SCR_MENU) && r_ships_visible[g] && q_hit;
        end
    endgenerate

    reg       tile_has_ship, tile_ship_p2, tile_ship_alive, tile_ship_seg_dmg, tile_ship_selected;
    reg [1:0] tile_ship_idx, tile_ship_dir, tile_ship_seg;

    wire [2:0] my_sel_gidx = IS_P2 ? ({1'b0, r_sel_ship} + 3'd3) : {1'b0, r_sel_ship};

    always @(*) begin
        tile_has_ship      = 1'b0;
        tile_ship_p2       = 1'b0;
        tile_ship_idx      = SHIP_BB;
        tile_ship_dir      = DIR_E;
        tile_ship_seg      = 2'd0;
        tile_ship_alive    = 1'b0;
        tile_ship_seg_dmg  = 1'b0;
        tile_ship_selected = 1'b0;

        if (ship_hit[0]) begin
            tile_has_ship      = 1'b1;
            tile_ship_p2       = 1'b0;
            tile_ship_idx      = SHIP_BB;
            tile_ship_dir      = ship_dir_flat[1:0];
            tile_ship_seg      = ship_seg_flat[1:0];
            tile_ship_alive    = r_ships_alive[0];
            tile_ship_seg_dmg  = (ship_hm_flat[2:0] >> ship_seg_flat[1:0]) & 1'b1;
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd0));
        end else if (ship_hit[1]) begin
            tile_has_ship      = 1'b1;
            tile_ship_p2       = 1'b0;
            tile_ship_idx      = SHIP_CR;
            tile_ship_dir      = ship_dir_flat[3:2];
            tile_ship_seg      = ship_seg_flat[3:2];
            tile_ship_alive    = r_ships_alive[1];
            tile_ship_seg_dmg  = (ship_hm_flat[5:3] >> ship_seg_flat[3:2]) & 1'b1;
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd1));
        end else if (ship_hit[2]) begin
            tile_has_ship      = 1'b1;
            tile_ship_p2       = 1'b0;
            tile_ship_idx      = SHIP_PB;
            tile_ship_dir      = ship_dir_flat[5:4];
            tile_ship_seg      = ship_seg_flat[5:4];
            tile_ship_alive    = r_ships_alive[2];
            tile_ship_seg_dmg  = (ship_hm_flat[8:6] >> ship_seg_flat[5:4]) & 1'b1;
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd2));
        end else if (ship_hit[3]) begin
            tile_has_ship      = 1'b1;
            tile_ship_p2       = 1'b1;
            tile_ship_idx      = SHIP_BB;
            tile_ship_dir      = ship_dir_flat[7:6];
            tile_ship_seg      = ship_seg_flat[7:6];
            tile_ship_alive    = r_ships_alive[3];
            tile_ship_seg_dmg  = (ship_hm_flat[11:9] >> ship_seg_flat[7:6]) & 1'b1;
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd3));
        end else if (ship_hit[4]) begin
            tile_has_ship      = 1'b1;
            tile_ship_p2       = 1'b1;
            tile_ship_idx      = SHIP_CR;
            tile_ship_dir      = ship_dir_flat[9:8];
            tile_ship_seg      = ship_seg_flat[9:8];
            tile_ship_alive    = r_ships_alive[4];
            tile_ship_seg_dmg  = (ship_hm_flat[14:12] >> ship_seg_flat[9:8]) & 1'b1;
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd4));
        end else if (ship_hit[5]) begin
            tile_has_ship      = 1'b1;
            tile_ship_p2       = 1'b1;
            tile_ship_idx      = SHIP_PB;
            tile_ship_dir      = ship_dir_flat[11:10];
            tile_ship_seg      = ship_seg_flat[11:10];
            tile_ship_alive    = r_ships_alive[5];
            tile_ship_seg_dmg  = (ship_hm_flat[17:15] >> ship_seg_flat[11:10]) & 1'b1;
            tile_ship_selected = (!VIEW_MASTER && (r_screen == SCR_PLACEMENT) && (my_sel_gidx == 3'd5));
        end
    end

    // -------------------------------------------------------------------------
    // 5. Connected Multi-Tile Ship Hull Geometry, Markers, Sonar & Reticle
    // -------------------------------------------------------------------------
    wire [1:0] ship_last_seg = (tile_ship_idx == SHIP_BB) ? 2'd2 : 2'd1;
    wire conn_e = ((tile_ship_dir == DIR_E) && (tile_ship_seg < ship_last_seg)) ||
                  ((tile_ship_dir == DIR_W) && (tile_ship_seg > 2'd0));
    wire conn_w = ((tile_ship_dir == DIR_W) && (tile_ship_seg < ship_last_seg)) ||
                  ((tile_ship_dir == DIR_E) && (tile_ship_seg > 2'd0));
    wire conn_s = ((tile_ship_dir == DIR_S) && (tile_ship_seg < ship_last_seg)) ||
                  ((tile_ship_dir == DIR_N) && (tile_ship_seg > 2'd0));
    wire conn_n = ((tile_ship_dir == DIR_N) && (tile_ship_seg < ship_last_seg)) ||
                  ((tile_ship_dir == DIR_S) && (tile_ship_seg > 2'd0));

    wire in_hull_x = (conn_w || (loc_x >= 5'd4)) && (conn_e || (loc_x <= 5'd27));
    wire in_hull_y = (conn_n || (loc_y >= 5'd4)) && (conn_s || (loc_y <= 5'd27));
    wire ship_box  = in_hull_x && in_hull_y;

    wire ship_bevel_hi   = ship_box && ((!conn_n && (loc_y == 5'd4))  || (!conn_w && (loc_x == 5'd4)));
    wire ship_bevel_dark = ship_box && ((!conn_s && (loc_y == 5'd27)) || (!conn_e && (loc_x == 5'd27)));
    wire ship_seam       = ship_box && ((conn_w && (loc_x == 5'd0)) || (conn_n && (loc_y == 5'd0)));

    wire ship_horiz     = (tile_ship_dir == DIR_E) || (tile_ship_dir == DIR_W);
    wire ship_deck_line = ship_box && (
                          (ship_horiz  && (loc_y == 5'd8  || loc_y == 5'd23) && (conn_w || loc_x >= 5'd8) && (conn_e || loc_x <= 5'd23)) ||
                          (!ship_horiz && (loc_x == 5'd8  || loc_x == 5'd23) && (conn_n || loc_y >= 5'd8) && (conn_s || loc_y <= 5'd23)));

    wire in_sel_x    = (conn_w || (loc_x >= 5'd2)) && (conn_e || (loc_x <= 5'd29));
    wire in_sel_y    = (conn_n || (loc_y >= 5'd2)) && (conn_s || (loc_y <= 5'd29));
    wire ship_sel_bd = tile_ship_selected && in_sel_x && in_sel_y && !ship_box;

    wire on_ship_tag_seg = tile_has_ship &&
                           ((tile_ship_idx == SHIP_BB) ? (tile_ship_seg == 2'd1) : (tile_ship_seg == 2'd0));
    wire in_ship_tag_box = on_ship_tag_seg && (cur_mark != MARK_HIT) &&
                           (loc_x >= 5'd7) && (loc_x <= 5'd24) && (loc_y >= 5'd10) && (loc_y <= 5'd21);
    wire bd_ship_tag_box = in_ship_tag_box &&
                           ((loc_x == 5'd7) || (loc_x == 5'd24) || (loc_y == 5'd10) || (loc_y == 5'd21));

    wire [4:0] water_glint_x = loc_x + anim_frame[6:2];
    wire on_water_glint = in_grid && (loc_y == 5'd26) &&
                          (water_glint_x >= 5'd12) && (water_glint_x <= 5'd17) &&
                          ((tile_col[0] ^ tile_row[0]) == 1'b1);

    wire [4:0] dx_c = (loc_x >= 5'd16) ? (loc_x - 5'd16) : (5'd16 - loc_x);
    wire [4:0] dy_c = (loc_y >= 5'd16) ? (loc_y - 5'd16) : (5'd16 - loc_y);
    wire miss_dot   = (dx_c <= 5'd4) && (dy_c <= 5'd4) && ((dx_c + dy_c) <= 5'd6);

    wire [4:0] diag_a = (loc_x >= loc_y) ? (loc_x - loc_y) : (loc_y - loc_x);
    wire [5:0] sum_xy = {1'b0, loc_x} + {1'b0, loc_y};
    wire [5:0] diag_b = (sum_xy >= 6'd31) ? (sum_xy - 6'd31) : (6'd31 - sum_xy);
    wire hit_cross    = (loc_x >= 5'd7) && (loc_x <= 5'd24) &&
                        (loc_y >= 5'd7) && (loc_y <= 5'd24) &&
                        ((diag_a <= 5'd1) || (diag_b <= 6'd1));

    wire my_turn_now = (IS_P2 && (r_turn == TURN_P2)) || (!IS_P2 && (r_turn == TURN_P1));
    wire on_aim_tile = !VIEW_MASTER && (r_screen == SCR_BATTLE) && in_grid &&
                       (tile_col == r_aim_col) && (tile_row == r_aim_row);
    wire aim_border  = on_aim_tile && (
                       (loc_x <= 5'd1) || (loc_x >= 5'd30) || (loc_y <= 5'd1) || (loc_y >= 5'd30) ||
                       ((loc_x == 5'd15 || loc_x == 5'd16) && (loc_y <= 5'd5 || loc_y >= 5'd26)) ||
                       ((loc_y == 5'd15 || loc_y == 5'd16) && (loc_x <= 5'd5 || loc_x >= 5'd26)));

    // 2x2 Sonar overlays + animated sweep line
    wire snr_p1_en = (r_screen != SCR_MENU) && (r_sonar_ttl > 2'd0) && r_snr_p1_v && (VIEW_MASTER || !IS_P2);
    wire snr_p2_en = (r_screen != SCR_MENU) && (r_sonar_ttl > 2'd0) && r_snr_p2_v && (VIEW_MASTER ||  IS_P2);

    wire [9:0] s1_x0 = GRID_X0 + {1'b0, r_snr_p1_c, 5'b00000};
    wire [9:0] s1_x1 = s1_x0 + 10'd64;
    wire [9:0] s1_y0 = GRID_Y0 + {2'b00, r_snr_p1_r, 5'b00000};
    wire [9:0] s1_y1 = s1_y0 + 10'd64;
    wire on_snr1_in   = snr_p1_en && (pix_x >= s1_x0) && (pix_x < s1_x1) && (pix_y >= s1_y0) && (pix_y < s1_y1);
    wire on_snr1_bd   = on_snr1_in && ((pix_x < (s1_x0 + 10'd3)) || (pix_x >= (s1_x1 - 10'd3)) ||
                                       (pix_y < (s1_y0 + 10'd3)) || (pix_y >= (s1_y1 - 10'd3)));
    wire on_snr1_scan = on_snr1_in && !on_snr1_bd && ((pix_y - s1_y0) == {4'd0, anim_frame[5:0]});

    wire [9:0] s2_x0 = GRID_X0 + {1'b0, r_snr_p2_c, 5'b00000};
    wire [9:0] s2_x1 = s2_x0 + 10'd64;
    wire [9:0] s2_y0 = GRID_Y0 + {2'b00, r_snr_p2_r, 5'b00000};
    wire [9:0] s2_y1 = s2_y0 + 10'd64;
    wire on_snr2_in   = snr_p2_en && (pix_x >= s2_x0) && (pix_x < s2_x1) && (pix_y >= s2_y0) && (pix_y < s2_y1);
    wire on_snr2_bd   = on_snr2_in && ((pix_x < (s2_x0 + 10'd3)) || (pix_x >= (s2_x1 - 10'd3)) ||
                                       (pix_y < (s2_y0 + 10'd3)) || (pix_y >= (s2_y1 - 10'd3)));
    wire on_snr2_scan = on_snr2_in && !on_snr2_bd && ((pix_y - s2_y0) == {4'd0, anim_frame[5:0]});

    // Grid lines, G|H center divider, and active aim column/row ruler highlights
    wire on_divider    = in_grid && (pix_x >= 10'd319) && (pix_x <= 10'd321);
    wire on_grid_ln    = in_grid && ((loc_x == 5'd0) || (loc_y == 5'd0) ||
                                     (pix_x == (GRID_X1 - 10'd1)) || (pix_y == (GRID_Y1 - 10'd1)));
    wire p1_rdy_thick  = (r_screen == SCR_PLACEMENT) && r_p1_ready;
    wire p2_rdy_thick  = (r_screen == SCR_PLACEMENT) && r_p2_ready;
    wire on_p1_frame   = in_grid && (pix_x < 10'd319) &&
                         ((pix_x == GRID_X0) || (pix_y == GRID_Y0) || (pix_y == (GRID_Y1 - 10'd1)) ||
                          (p1_rdy_thick && ((pix_x == (GRID_X0 + 10'd1)) || (pix_y == (GRID_Y0 + 10'd1)) || (pix_y == (GRID_Y1 - 10'd2)))));
    wire on_p2_frame   = in_grid && (pix_x > 10'd321) &&
                         ((pix_x == (GRID_X1 - 10'd1)) || (pix_y == GRID_Y0) || (pix_y == (GRID_Y1 - 10'd1)) ||
                          (p2_rdy_thick && ((pix_x == (GRID_X1 - 10'd2)) || (pix_y == (GRID_Y0 + 10'd1)) || (pix_y == (GRID_Y1 - 10'd2)))));

    wire aim_ui_en      = !VIEW_MASTER && (r_screen == SCR_BATTLE);
    wire in_aim_col_hdr = aim_ui_en && (pix_y >= 10'd101) && (pix_y < 10'd115) &&
                          (pix_x >= GRID_X0) && (pix_x < GRID_X1) && (tile_col == r_aim_col);
    wire in_aim_row_hdr = aim_ui_en && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) &&
                          (tile_row == r_aim_row) && (loc_y >= 5'd6) && (loc_y <= 5'd25) &&
                          (((pix_x >= 10'd70) && (pix_x <= 10'd86)) || ((pix_x >= 10'd552) && (pix_x <= 10'd568)));

    // -------------------------------------------------------------------------
    // 6. Menu, Victory & Bottom Bar Panel Geometry
    // -------------------------------------------------------------------------
    wire show_menu     = (r_screen == SCR_MENU);
    wire show_vic      = (r_screen == SCR_VICTORY);
    wire both_links_ok = r_link_ok_p1 && r_link_ok_p2;

    wire in_vic_card   = show_vic && (pix_x >= 10'd136) && (pix_x < 10'd504) && (pix_y >= 10'd198) && (pix_y < 10'd290);
    wire bd_vic_card   = in_vic_card && ((pix_x < 10'd138) || (pix_x >= 10'd502) || (pix_y < 10'd200) || (pix_y >= 10'd288));
    wire on_vic_hr     = show_vic && (pix_y == 10'd240) && (pix_x >= 10'd156) && (pix_x < 10'd484);

    wire in_menu_card  = show_menu && (pix_x >= 10'd120) && (pix_x < 10'd520) && (pix_y >= 10'd132) && (pix_y < 10'd356);
    wire bd_menu_card  = in_menu_card && ((pix_x < 10'd122) || (pix_x >= 10'd518) || (pix_y < 10'd134) || (pix_y >= 10'd354));
    wire on_menu_hr    = show_menu && (pix_y == 10'd190) && (pix_x >= 10'd144) && (pix_x < 10'd496);

    wire in_m_btn_t    = show_menu && VIEW_MASTER && (pix_x >= 10'd196) && (pix_x < 10'd336) && (pix_y >= 10'd204) && (pix_y < 10'd234);
    wire bd_m_btn_t    = in_m_btn_t && ((pix_x < 10'd198) || (pix_x >= 10'd334) || (pix_y < 10'd206) || (pix_y >= 10'd232));
    wire in_m_btn_u    = show_menu && VIEW_MASTER && (pix_x >= 10'd348) && (pix_x < 10'd488) && (pix_y >= 10'd204) && (pix_y < 10'd234);
    wire bd_m_btn_u    = in_m_btn_u && ((pix_x < 10'd350) || (pix_x >= 10'd486) || (pix_y < 10'd206) || (pix_y >= 10'd232));
    wire in_m_btn_go   = show_menu && VIEW_MASTER && (pix_x >= 10'd192) && (pix_x < 10'd448) && (pix_y >= 10'd274) && (pix_y < 10'd308);
    wire bd_m_btn_go   = in_m_btn_go && ((pix_x < 10'd194) || (pix_x >= 10'd446) || (pix_y < 10'd276) || (pix_y >= 10'd306));
    wire in_s_mode_box = show_menu && !VIEW_MASTER && (pix_x >= 10'd192) && (pix_x < 10'd448) && (pix_y >= 10'd210) && (pix_y < 10'd240);
    wire bd_s_mode_box = in_s_mode_box && ((pix_x < 10'd194) || (pix_x >= 10'd446) || (pix_y < 10'd212) || (pix_y >= 10'd238));

    wire in_card0      = VIEW_MASTER && (pix_x >= 10'd24)  && (pix_x < 10'd216) && (pix_y >= 10'd382) && (pix_y < 10'd446);
    wire bd_card0      = in_card0 && ((pix_x < 10'd26)  || (pix_x >= 10'd214) || (pix_y < 10'd384) || (pix_y >= 10'd444));
    wire in_card1      = VIEW_MASTER && (pix_x >= 10'd232) && (pix_x < 10'd424) && (pix_y >= 10'd382) && (pix_y < 10'd446);
    wire bd_card1      = in_card1 && ((pix_x < 10'd234) || (pix_x >= 10'd422) || (pix_y < 10'd384) || (pix_y >= 10'd444));
    wire in_chg_box    = VIEW_MASTER && (pix_x >= 10'd440) && (pix_x < 10'd616) && (pix_y >= 10'd382) && (pix_y < 10'd446);
    wire bd_chg_box    = in_chg_box && ((pix_x < 10'd442) || (pix_x >= 10'd614) || (pix_y < 10'd384) || (pix_y >= 10'd444));
    wire in_chg_p0     = VIEW_MASTER && (pix_x >= 10'd460) && (pix_x < 10'd520) && (pix_y >= 10'd412) && (pix_y < 10'd432);
    wire in_chg_p1     = VIEW_MASTER && (pix_x >= 10'd536) && (pix_x < 10'd596) && (pix_y >= 10'd412) && (pix_y < 10'd432);
    wire slots_full    = (r_slot0 != SKILL_EMPTY) && (r_slot1 != SKILL_EMPTY);

    wire show_s_place_bar = !VIEW_MASTER && (r_screen == SCR_PLACEMENT) && r_link_ok_p1;
    wire in_sp_b0     = show_s_place_bar && (pix_x >= 10'd48)  && (pix_x < 10'd224) && (pix_y >= 10'd384) && (pix_y < 10'd420);
    wire bd_sp_b0     = in_sp_b0 && ((pix_x < 10'd50)  || (pix_x >= 10'd222) || (pix_y < 10'd386) || (pix_y >= 10'd418));
    wire in_sp_b1     = show_s_place_bar && (pix_x >= 10'd240) && (pix_x < 10'd400) && (pix_y >= 10'd384) && (pix_y < 10'd420);
    wire bd_sp_b1     = in_sp_b1 && ((pix_x < 10'd242) || (pix_x >= 10'd398) || (pix_y < 10'd386) || (pix_y >= 10'd418));
    wire in_sp_b2     = show_s_place_bar && (pix_x >= 10'd416) && (pix_x < 10'd592) && (pix_y >= 10'd384) && (pix_y < 10'd420);
    wire bd_sp_b2     = in_sp_b2 && ((pix_x < 10'd418) || (pix_x >= 10'd590) || (pix_y < 10'd386) || (pix_y >= 10'd418));
    wire in_s_ban     = !VIEW_MASTER && !show_s_place_bar && (pix_x >= 10'd48) && (pix_x < 10'd592) && (pix_y >= 10'd384) && (pix_y < 10'd438);
    wire bd_s_ban     = in_s_ban && ((pix_x < 10'd50) || (pix_x >= 10'd590) || (pix_y < 10'd386) || (pix_y >= 10'd436));
    wire in_foot_pill = (pix_x >= 10'd48) && (pix_x < 10'd168) && (pix_y >= 10'd454) && (pix_y < 10'd474);
    wire bd_foot_pill = in_foot_pill && ((pix_x == 10'd48) || (pix_x == 10'd167) || (pix_y == 10'd454) || (pix_y == 10'd473));

    wire on_frz_p1_strip = (r_screen != SCR_MENU) && r_freeze_p1 && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) && (pix_x >= 10'd88)  && (pix_x < 10'd94);
    wire on_frz_p2_strip = (r_screen != SCR_MENU) && r_freeze_p2 && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) && (pix_x >= 10'd546) && (pix_x < 10'd552);

    // -------------------------------------------------------------------------
    // 7. Dedicated ES2E3 Info Bar Sub-Module (with Bitmap ROM Sprites)
    // -------------------------------------------------------------------------
    wire [11:0] info_rgb;
    wire        info_txt_en;
    wire [6:0]  info_txt_char;
    wire [2:0]  info_txt_row;
    wire [2:0]  info_txt_col;
    wire [11:0] info_txt_color;

    vga_info_bar #(
        .VIEW_MASTER (VIEW_MASTER),
        .IS_P2       (IS_P2)
    ) u_info_bar (
        .pix_x          (pix_x),
        .pix_y          (pix_y),
        .anim_frame     (anim_frame),
        .r_screen       (r_screen),
        .r_turn         (r_turn),
        .r_winner       (r_winner),
        .r_round_lim_en (r_round_lim_en),
        .r_rounds_left  (r_rounds_left),
        .r_p1_ready     (r_p1_ready),
        .r_p2_ready     (r_p2_ready),
        .r_freeze_p1    (r_freeze_p1),
        .r_freeze_p2    (r_freeze_p2),
        .r_p1_hp        (r_p1_hp),
        .r_p2_hp        (r_p2_hp),
        .r_link_ok_p1   (r_link_ok_p1),
        .r_link_ok_p2   (r_link_ok_p2),
        .r_easter_egg   (r_easter_egg),
        .info_rgb       (info_rgb),
        .txt_en         (info_txt_en),
        .txt_char       (info_txt_char),
        .txt_row        (info_txt_row),
        .txt_col        (info_txt_col),
        .txt_color      (info_txt_color)
    );

    // -------------------------------------------------------------------------
    // 8. Dedicated HUD & Overlay Text Sub-Module + Single Shared 5x7 Font ROM
    // -------------------------------------------------------------------------
    wire        hud_txt_en;
    wire [6:0]  hud_txt_char;
    wire [2:0]  hud_txt_row;
    wire [2:0]  hud_txt_col;
    wire [11:0] hud_txt_color;

    vga_hud_text #(
        .VIEW_MASTER (VIEW_MASTER),
        .IS_P2       (IS_P2)
    ) u_hud_text (
        .pix_x             (pix_x),
        .pix_y             (pix_y),
        .anim_frame        (anim_frame),
        .tile_col          (tile_col),
        .tile_row          (tile_row),
        .loc_x             (loc_x),
        .loc_y             (loc_y),
        .in_ship_tag_box   (in_ship_tag_box),
        .tile_ship_idx     (tile_ship_idx),
        .tile_ship_alive   (tile_ship_alive),
        .aim_ui_en         (aim_ui_en),
        .show_menu         (show_menu),
        .in_menu_card      (in_menu_card),
        .show_vic          (show_vic),
        .in_vic_card       (in_vic_card),
        .show_s_place_bar  (show_s_place_bar),
        .slots_full        (slots_full),
        .my_turn_now       (my_turn_now),
        .r_screen          (r_screen),
        .r_winner          (r_winner),
        .r_round_lim_en    (r_round_lim_en),
        .r_p1_hp           (r_p1_hp),
        .r_p2_hp           (r_p2_hp),
        .r_slot0           (r_slot0),
        .r_slot1           (r_slot1),
        .r_charge_cnt      (r_charge_cnt),
        .r_sel_ship        (r_sel_ship),
        .r_local_ready     (r_local_ready),
        .r_aim_col         (r_aim_col),
        .r_aim_row         (r_aim_row),
        .r_banner_active   (r_banner_active),
        .r_banner_skill    (r_banner_skill),
        .r_link_ok_p1      (r_link_ok_p1),
        .r_link_ok_p2      (r_link_ok_p2),
        .r_easter_egg      (r_easter_egg),
        .r_place_err_flash (r_place_err_flash),
        .txt_en            (hud_txt_en),
        .txt_char          (hud_txt_char),
        .txt_row           (hud_txt_row),
        .txt_col           (hud_txt_col),
        .txt_color         (hud_txt_color)
    );

    wire        in_info_zone = (pix_y < INFO_H);
    wire        txt_en       = in_info_zone ? info_txt_en    : hud_txt_en;
    wire [6:0]  txt_char     = in_info_zone ? info_txt_char  : hud_txt_char;
    wire [2:0]  txt_row      = in_info_zone ? info_txt_row   : hud_txt_row;
    wire [2:0]  txt_col      = in_info_zone ? info_txt_col   : hud_txt_col;
    wire [11:0] txt_color    = in_info_zone ? info_txt_color : hud_txt_color;

    wire font_px;
    font_5x7 u_font (
        .ascii (txt_char),
        .row   (txt_row),
        .col   (txt_col),
        .pixel (font_px)
    );
    wire txt_on = txt_en && font_px;

    // -------------------------------------------------------------------------
    // 9. Final Pixel Color Compositor, CRT Filter & 1-Cycle Registered Output
    // -------------------------------------------------------------------------
    reg [11:0] rgb_comb;

    always @(*) begin
        rgb_comb = COL_BG_MARGIN;

        if (in_info_zone) begin
            // Exact 100 px tall ES2E3 Info Bar (y = 0..99)
            rgb_comb = info_rgb;
        end else if (pix_y < GRID_Y0) begin
            // Column label header strip (A..N, y = 100..115) + Active Aim Highlight
            rgb_comb = COL_BG_MARGIN;
            if (in_aim_col_hdr) begin
                rgb_comb = (pix_y == 10'd114) ? COL_RETICLE : 12'h135;
            end
        end else if (pix_y >= GRID_Y1) begin
            // Bottom Bar (y = 372..479)
            rgb_comb = COL_BG_HUD;
            if (pix_y <= 10'd373) begin
                rgb_comb = r_hit_flash ? COL_RED : COL_THEME;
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
                rgb_comb = (slots_full || r_charge_cnt) ? COL_CYAN : 12'h123;
            end else if (in_chg_p1) begin
                rgb_comb = slots_full ? COL_AMBER : 12'h123;
            end else if (in_chg_box) begin
                rgb_comb = COL_CARD_EMPTY;
            end else if (bd_sp_b0) begin
                rgb_comb = r_place_err_flash ? COL_RED : COL_THEME;
            end else if (in_sp_b0) begin
                rgb_comb = r_place_err_flash ? COL_RED_BG : COL_CARD_BG;
            end else if (bd_sp_b1) begin
                rgb_comb = COL_BORDER_UI;
            end else if (in_sp_b1) begin
                rgb_comb = COL_CARD_EMPTY;
            end else if (bd_sp_b2) begin
                rgb_comb = COL_GREEN;
            end else if (in_sp_b2) begin
                rgb_comb = r_local_ready ? COL_GREEN_BG : COL_CARD_EMPTY;
            end else if (bd_s_ban) begin
                rgb_comb = !r_link_ok_p1 ? COL_RED :
                           (r_banner_active ? skill_color({1'b0, r_banner_skill} + 3'd1) :
                           ((r_screen == SCR_BATTLE && my_turn_now) ? COL_RETICLE : COL_BORDER_UI));
            end else if (in_s_ban) begin
                rgb_comb = !r_link_ok_p1 ? COL_RED_BG : (r_banner_active ? COL_CARD_BG : COL_CARD_EMPTY);
            end else if (bd_foot_pill) begin
                rgb_comb = (r_screen == SCR_BATTLE && !VIEW_MASTER) ? COL_RETICLE : COL_THEME;
            end else if (in_foot_pill) begin
                rgb_comb = COL_PANEL_IN;
            end
        end else if (in_grid) begin
            // 14x8 Battlefield Grid (or Framed Menu / Victory Overlay)
            rgb_comb = ((tile_col[0] ^ tile_row[0]) ? COL_WATER_A : COL_WATER_B);
            if (on_water_glint) begin
                rgb_comb = COL_WATER_GLNT;
            end
            if (on_grid_ln) begin
                rgb_comb = COL_GRID;
            end
            if (on_p1_frame) begin
                rgb_comb = p1_rdy_thick ? COL_GREEN :
                           ((r_screen == SCR_BATTLE && r_hit_flash) ? COL_AMBER : COL_THEME_P1);
            end else if (on_p2_frame) begin
                rgb_comb = p2_rdy_thick ? COL_GREEN :
                           ((r_screen == SCR_BATTLE && r_hit_flash) ? COL_AMBER : COL_THEME_P2);
            end

            if (show_menu && in_menu_card) begin
                rgb_comb = COL_PANEL_BG;
                if (bd_menu_card) begin
                    rgb_comb = COL_THEME;
                end else if (on_menu_hr) begin
                    rgb_comb = COL_BORDER_UI;
                end else if (bd_m_btn_t) begin
                    rgb_comb = r_round_lim_en ? COL_BTN_SEL_BD : COL_BORDER_DIM;
                end else if (in_m_btn_t) begin
                    rgb_comb = r_round_lim_en ? COL_BTN_SEL_BG : COL_PANEL_IN;
                end else if (bd_m_btn_u) begin
                    rgb_comb = !r_round_lim_en ? COL_BTN_SEL_BD : COL_BORDER_DIM;
                end else if (in_m_btn_u) begin
                    rgb_comb = !r_round_lim_en ? COL_BTN_SEL_BG : COL_PANEL_IN;
                end else if (bd_m_btn_go) begin
                    rgb_comb = both_links_ok ? (anim_frame[4] ? COL_WHITE : COL_GREEN) : COL_RED;
                end else if (in_m_btn_go) begin
                    rgb_comb = both_links_ok ? COL_GREEN_BG : COL_RED_BG;
                end else if (bd_s_mode_box) begin
                    rgb_comb = COL_THEME;
                end else if (in_s_mode_box) begin
                    rgb_comb = COL_PANEL_IN;
                end
            end else if (show_vic && in_vic_card) begin
                rgb_comb = COL_PANEL_BG;
                if (bd_vic_card) begin
                    rgb_comb = anim_frame[4] ? COL_WHITE :
                               ((r_winner == WIN_P1) ? COL_THEME_P1 :
                               ((r_winner == WIN_P2) ? COL_THEME_P2 : COL_AMBER));
                end else if (on_vic_hr) begin
                    rgb_comb = COL_BORDER_UI;
                end
            end else begin
                if (tile_has_ship) begin
                    if (ship_sel_bd) begin
                        rgb_comb = r_place_err_flash ? COL_RED : (anim_frame[4] ? COL_WHITE : COL_RETICLE);
                    end else if (ship_box) begin
                        if (tile_ship_selected && r_place_err_flash) begin
                            rgb_comb = ship_bevel_hi ? COL_AMBER : (ship_bevel_dark ? COL_SHIP_DARK : COL_RED);
                        end else if (!tile_ship_alive) begin
                            rgb_comb = (ship_bevel_dark || ship_seam) ? COL_SHIP_DARK : COL_SHIP_SUNK;
                        end else if (tile_ship_seg_dmg) begin
                            rgb_comb = ship_bevel_hi ? COL_SHIP_DMG_H :
                                       (ship_bevel_dark ? COL_SHIP_DARK : (anim_frame[4] ? COL_SHIP_DMG_P : COL_SHIP_DMG));
                        end else if (!tile_ship_p2) begin
                            rgb_comb = ship_bevel_hi ? COL_P1_HI :
                                       ((ship_bevel_dark || ship_seam || ship_deck_line) ? COL_P1_DARK : COL_P1_HULL);
                        end else begin
                            rgb_comb = ship_bevel_hi ? COL_P2_HI :
                                       ((ship_bevel_dark || ship_seam || ship_deck_line) ? COL_P2_DARK : COL_P2_HULL);
                        end

                        if (bd_ship_tag_box) begin
                            rgb_comb = COL_WHITE;
                        end else if (in_ship_tag_box) begin
                            rgb_comb = COL_SHIP_TAG;
                        end
                    end
                end

                if ((cur_mark == MARK_MISS) && miss_dot) begin
                    rgb_comb = COL_MARK_MISS;
                end else if ((cur_mark == MARK_HIT) && hit_cross) begin
                    rgb_comb = COL_MARK_HIT;
                end

                if (on_snr1_scan) begin
                    rgb_comb = r_snr_p1_det ? COL_SONAR_DET : COL_SONAR_CLR;
                end
                if (on_snr2_scan) begin
                    rgb_comb = r_snr_p2_det ? COL_SONAR_DET : COL_SONAR_CLR;
                end
                if (on_snr1_bd) begin
                    rgb_comb = r_snr_p1_det ? ((pix_x[2] ^ pix_y[2]) ? COL_SONAR_DET : COL_SONAR_DET2) : COL_SONAR_CLR;
                end
                if (on_snr2_bd) begin
                    rgb_comb = r_snr_p2_det ? ((pix_x[2] ^ pix_y[2]) ? COL_SONAR_DET : COL_SONAR_DET2) : COL_SONAR_CLR;
                end

                if (aim_border) begin
                    rgb_comb = (my_turn_now && anim_frame[4]) ? COL_WHITE : COL_RETICLE;
                end

                if (on_divider) begin
                    rgb_comb = COL_DIVIDER;
                end
            end
        end else begin
            // Left/Right side margins + Active Aim Row Highlight + Freeze Strips
            rgb_comb = COL_BG_MARGIN;
            if (in_aim_row_hdr) begin
                rgb_comb = ((pix_x == 10'd86) || (pix_x == 10'd552)) ? COL_RETICLE : 12'h135;
            end
            if (on_frz_p1_strip || on_frz_p2_strip) begin
                rgb_comb = COL_FREEZE;
            end
        end

        // Crisp bitmap text sits on top of Info Bar / Menu / Ship Tags / Bottom bar
        if (txt_on) begin
            rgb_comb = txt_color;
        end

        // SW[2] Retro Naval CRT Scanline Mode (subtle dimming on odd lines)
        if (r_crt_mode && pix_y[0]) begin
            rgb_comb = {1'b0, rgb_comb[11:9], 1'b0, rgb_comb[7:5], 1'b0, rgb_comb[3:1]};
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
