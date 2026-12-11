`timescale 1ns / 1ps

// module: vga_renderer
// purpose: 640x480 @ 60 Hz 12-bit RGB444 pixel generator for BattleshipPlus (Group O).
//          supports both Master global view (VIEW_MASTER=1) and Slave private view
//          (VIEW_MASTER=0, IS_P2=0/1).
//          features:
//            - ES2E3 compliant 100 px tall full-width Info Bar (y = 0..99) on every
//              display with Group O unique colors, game title, all 3 group members
//              (ready to swap to student IDs), live synchronized fleet HP & match
//              status, and an animated 60 Hz rotating naval radar scope sprite
//            - framed BATTLESHIP PLUS menu overlay (Timed 15R vs Unlimited & links)
//            - connected multi-tile Blue (P1) & Red (P2) warships with BB/CR/PB tags
//            - 60 Hz animations (radar sweep, ocean wave shimmer, pulsing reticle,
//              animated Sonar scanline, ember pulse) + SW[2] CRT scanline easter egg
//            - power-of-2 32x32 tiles & shared 5x7 font ROM (zero hardware division)
//            - tear-free vertical-blanking snapshot in the 25 MHz clock domain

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

    // Visual feature toggles & QoL feedback from board logic (safe to tie 1'b0 in legacy benches)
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
            snap_init       <= 1'b0;
            vblank_prev     <= 1'b0;
            anim_frame      <= 8'd0;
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
                r_crt_mode        <= crt_mode;
                r_easter_egg      <= easter_egg;
                r_place_err_flash <= place_err_flash;
                r_hit_flash       <= hit_flash;
            end
        end
    end

    // -------------------------------------------------------------------------
    // 2. Group O Color Palette (Midnight Teal-Navy + Gold/Blue/Red/Purple)
    // -------------------------------------------------------------------------
    localparam [11:0] COL_BG_INFO    = 12'h013; // Group O unique deep teal-navy Info Bar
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

    localparam [11:0] COL_THEME_M    = 12'h95F; // Master purple accent
    localparam [11:0] COL_THEME_P1   = 12'h3AF; // P1 blue/cyan accent
    localparam [11:0] COL_THEME_P2   = 12'hF45; // P2 red/coral accent
    localparam [11:0] COL_THEME      = VIEW_MASTER ? COL_THEME_M :
                                       (IS_P2 ? COL_THEME_P2 : COL_THEME_P1);

    // Team-colored connected ship hulls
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

    localparam [11:0] COL_RADAR_BG   = 12'h021;
    localparam [11:0] COL_RADAR_RING = 12'h153;
    localparam [11:0] COL_RADAR_BEAM = 12'h4F6;

    localparam [11:0] COL_WHITE      = 12'hFFF;
    localparam [11:0] COL_GRAY       = 12'h89A;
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
    // 4. 6-Ship Geometry Query (packed flat vectors -> zero Verilog-2005 warnings)
    // -------------------------------------------------------------------------
    wire [5:0]  ship_hit;
    wire [11:0] ship_seg_flat; // 6 x 2 bits
    wire [17:0] ship_hm_flat;  // 6 x 3 bits
    wire [11:0] ship_dir_flat; // 6 x 2 bits

    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_vga_ships
            localparam [0:0] G_P2  = (g >= 3) ? 1'b1 : 1'b0;
            localparam [1:0] G_IDX = (g >= 3) ? (g - 3) : g;

            wire [3:0] s_c  = r_ships_flat[g*12 + 8 +: 4];
            wire [2:0] s_r  = r_ships_flat[g*12 + 5 +: 3];
            wire [1:0] s_d  = r_ships_flat[g*12 + 3 +: 2];
            assign ship_hm_flat[g*3 +: 3]  = r_ships_flat[g*12 + 0 +: 3];
            assign ship_dir_flat[g*2 +: 2] = s_d;

            wire [1:0] u_len;
            wire       u_s2, u_ib;
            wire [3:0] u_c0, u_c1, u_c2;
            wire [2:0] u_r0, u_r1, u_r2;
            wire       q_hit;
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

    // Resolve whichever visible ship occupies (tile_col, tile_row)
    reg       tile_has_ship;
    reg       tile_ship_p2;
    reg [1:0] tile_ship_idx;
    reg [1:0] tile_ship_dir;
    reg [1:0] tile_ship_seg;
    reg       tile_ship_alive;
    reg       tile_ship_seg_dmg;
    reg       tile_ship_selected;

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
    // 5. Animated 60 Hz Radar Scope Sprite Inside 100 px Info Bar (x=554..625, y=14..85)
    // -------------------------------------------------------------------------
    wire in_radar_box = (pix_x >= 10'd554) && (pix_x <= 10'd626) &&
                        (pix_y >= 10'd14)  && (pix_y <= 10'd86);
    wire signed [7:0] rad_dx = $signed({1'b0, pix_x[6:0]}) - 8'sd78; // 590 - 512 = 78
    wire signed [7:0] rad_dy = $signed({1'b0, pix_y[6:0]}) - 8'sd50;
    wire [6:0] rad_ax = rad_dx[7] ? (~rad_dx[6:0] + 7'd1) : rad_dx[6:0];
    wire [6:0] rad_ay = rad_dy[7] ? (~rad_dy[6:0] + 7'd1) : rad_dy[6:0];
    wire [13:0] rad_r2 = (rad_ax * rad_ax) + (rad_ay * rad_ay);

    wire in_radar_disc = in_radar_box && (rad_r2 <= 14'd1225);  // r <= 35
    wire on_radar_rim  = in_radar_box && (rad_r2 >= 14'd1089) && (rad_r2 <= 14'd1225);
    wire on_radar_ring = in_radar_disc && (
                         ((rad_r2 >= 14'd361) && (rad_r2 <= 14'd420)) ||
                         (rad_dx == 8'sd0) || (rad_dy == 8'sd0));

    // 8-direction rotating radar beam (1 full revolution every ~1.1 s at 60 Hz)
    wire [2:0] sweep_oct = anim_frame[5:3];
    reg        on_radar_beam;
    always @(*) begin
        on_radar_beam = 1'b0;
        if (in_radar_disc && !on_radar_rim) begin
            case (sweep_oct)
                3'd0: on_radar_beam = (rad_dy <= 8'sd0) && (rad_ax <= 7'd1);
                3'd1: on_radar_beam = (rad_dx >= 8'sd0) && (rad_dy <= 8'sd0) && (rad_ax >= rad_ay ? (rad_ax - rad_ay <= 7'd2) : (rad_ay - rad_ax <= 7'd2));
                3'd2: on_radar_beam = (rad_dx >= 8'sd0) && (rad_ay <= 7'd1);
                3'd3: on_radar_beam = (rad_dx >= 8'sd0) && (rad_dy >= 8'sd0) && (rad_ax >= rad_ay ? (rad_ax - rad_ay <= 7'd2) : (rad_ay - rad_ax <= 7'd2));
                3'd4: on_radar_beam = (rad_dy >= 8'sd0) && (rad_ax <= 7'd1);
                3'd5: on_radar_beam = (rad_dx <= 8'sd0) && (rad_dy >= 8'sd0) && (rad_ax >= rad_ay ? (rad_ax - rad_ay <= 7'd2) : (rad_ay - rad_ax <= 7'd2));
                3'd6: on_radar_beam = (rad_dx <= 8'sd0) && (rad_ay <= 7'd1);
                3'd7: on_radar_beam = (rad_dx <= 8'sd0) && (rad_dy <= 8'sd0) && (rad_ax >= rad_ay ? (rad_ax - rad_ay <= 7'd2) : (rad_ay - rad_ax <= 7'd2));
            endcase
        end
    end
    // Pulsing target blip at (+14, -12) inside radar scope
    wire on_radar_blip = in_radar_disc && !anim_frame[4] &&
                         (rad_dx >= 8'sd12) && (rad_dx <= 8'sd16) &&
                         (rad_dy >= -8'sd14) && (rad_dy <= -8'sd10);

    // Animated wave pulse bar along bottom of Info Bar (y = 89..93, x = 16..539)
    wire in_info_wave = (pix_y >= 10'd89) && (pix_y <= 10'd93) &&
                        (pix_x >= 10'd16) && (pix_x < 10'd540);
    wire [5:0] wave_phase = pix_x[6:1] + anim_frame[5:0];
    wire on_info_wave_hi  = in_info_wave && (wave_phase[4:2] == 3'b000);

    // -------------------------------------------------------------------------
    // 6. Connected Multi-Tile Ship Hull Geometry, Markers, Sonar & Reticle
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

    wire ship_horiz      = (tile_ship_dir == DIR_E) || (tile_ship_dir == DIR_W);
    wire ship_deck_line  = ship_box && (
                           (ship_horiz  && (loc_y == 5'd8  || loc_y == 5'd23) && (conn_w || loc_x >= 5'd8) && (conn_e || loc_x <= 5'd23)) ||
                           (!ship_horiz && (loc_x == 5'd8  || loc_x == 5'd23) && (conn_n || loc_y >= 5'd8) && (conn_s || loc_y <= 5'd23)));

    wire in_sel_x = (conn_w || (loc_x >= 5'd2)) && (conn_e || (loc_x <= 5'd29));
    wire in_sel_y = (conn_n || (loc_y >= 5'd2)) && (conn_s || (loc_y <= 5'd29));
    wire ship_sel_bd = tile_ship_selected && in_sel_x && in_sel_y && !ship_box;

    // Nameplate badge (BB on seg 1 of Battleship, CR/PB on seg 0 of Cruiser/Patrol Boat)
    wire on_ship_tag_seg = tile_has_ship &&
                           ((tile_ship_idx == SHIP_BB) ? (tile_ship_seg == 2'd1) : (tile_ship_seg == 2'd0));
    wire in_ship_tag_box = on_ship_tag_seg && (cur_mark != MARK_HIT) &&
                           (loc_x >= 5'd7) && (loc_x <= 5'd24) && (loc_y >= 5'd10) && (loc_y <= 5'd21);
    wire bd_ship_tag_box = in_ship_tag_box &&
                           ((loc_x == 5'd7) || (loc_x == 5'd24) || (loc_y == 5'd10) || (loc_y == 5'd21));

    // Subtle animated ocean wave shimmer (keeps tile interior (10,10) untouched!)
    wire [4:0] water_glint_x = loc_x + anim_frame[6:2];
    wire on_water_glint = in_grid && (loc_y == 5'd26) &&
                          (water_glint_x >= 5'd12) && (water_glint_x <= 5'd17) &&
                          ((tile_col[0] ^ tile_row[0]) == 1'b1);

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

    // Aiming reticle (Slave BATTLE mode only, pulses cleanly on active turn)
    wire my_turn_now = (IS_P2 && (r_turn == TURN_P2)) || (!IS_P2 && (r_turn == TURN_P1));
    wire on_aim_tile = !VIEW_MASTER && (r_screen == SCR_BATTLE) && in_grid &&
                       (tile_col == r_aim_col) && (tile_row == r_aim_row);
    wire aim_border  = on_aim_tile && (
                       (loc_x <= 5'd1) || (loc_x >= 5'd30) || (loc_y <= 5'd1) || (loc_y >= 5'd30) ||
                       ((loc_x == 5'd15 || loc_x == 5'd16) && (loc_y <= 5'd5 || loc_y >= 5'd26)) ||
                       ((loc_y == 5'd15 || loc_y == 5'd16) && (loc_x <= 5'd5 || loc_x >= 5'd26)));

    // 2x2 Sonar Overlay Box + animated horizontal sweep line
    wire snr_p1_en = (r_screen != SCR_MENU) && (r_sonar_ttl > 2'd0) && r_snr_p1_v && (VIEW_MASTER || !IS_P2);
    wire snr_p2_en = (r_screen != SCR_MENU) && (r_sonar_ttl > 2'd0) && r_snr_p2_v && (VIEW_MASTER ||  IS_P2);

    wire [9:0] s1_x0 = GRID_X0 + {1'b0, r_snr_p1_c, 5'b00000};
    wire [9:0] s1_x1 = s1_x0 + 10'd64;
    wire [9:0] s1_y0 = GRID_Y0 + {2'b00, r_snr_p1_r, 5'b00000};
    wire [9:0] s1_y1 = s1_y0 + 10'd64;

    wire on_snr1_in   = snr_p1_en && (pix_x >= s1_x0) && (pix_x < s1_x1) && (pix_y >= s1_y0) && (pix_y < s1_y1);
    wire on_snr1_bd   = on_snr1_in && (
                        (pix_x < (s1_x0 + 10'd3)) || (pix_x >= (s1_x1 - 10'd3)) ||
                        (pix_y < (s1_y0 + 10'd3)) || (pix_y >= (s1_y1 - 10'd3)));
    wire on_snr1_scan = on_snr1_in && !on_snr1_bd && ((pix_y - s1_y0) == {4'd0, anim_frame[5:0]});

    wire [9:0] s2_x0 = GRID_X0 + {1'b0, r_snr_p2_c, 5'b00000};
    wire [9:0] s2_x1 = s2_x0 + 10'd64;
    wire [9:0] s2_y0 = GRID_Y0 + {2'b00, r_snr_p2_r, 5'b00000};
    wire [9:0] s2_y1 = s2_y0 + 10'd64;

    wire on_snr2_in   = snr_p2_en && (pix_x >= s2_x0) && (pix_x < s2_x1) && (pix_y >= s2_y0) && (pix_y < s2_y1);
    wire on_snr2_bd   = on_snr2_in && (
                        (pix_x < (s2_x0 + 10'd3)) || (pix_x >= (s2_x1 - 10'd3)) ||
                        (pix_y < (s2_y0 + 10'd3)) || (pix_y >= (s2_y1 - 10'd3)));
    wire on_snr2_scan = on_snr2_in && !on_snr2_bd && ((pix_y - s2_y0) == {4'd0, anim_frame[5:0]});

    // Center G|H divider (3 px thick bright white line at x = 319..321) + colored half-board frame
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

    // Active Aiming Column & Row Ruler Highlights (Slave BATTLE QoL)
    wire aim_ui_en      = !VIEW_MASTER && (r_screen == SCR_BATTLE);
    wire in_aim_col_hdr = aim_ui_en && (pix_y >= 10'd101) && (pix_y < 10'd115) &&
                          (pix_x >= GRID_X0) && (pix_x < GRID_X1) && (tile_col == r_aim_col);
    wire in_aim_row_hdr = aim_ui_en && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) &&
                          (tile_row == r_aim_row) && (loc_y >= 5'd6) && (loc_y <= 5'd25) &&
                          (((pix_x >= 10'd70) && (pix_x <= 10'd86)) || ((pix_x >= 10'd552) && (pix_x <= 10'd568)));

    // -------------------------------------------------------------------------
    // 7. Framed Menu & Victory Overlay Geometry (centered inside GRID_Y0..GRID_Y1)
    // -------------------------------------------------------------------------
    wire show_menu = (r_screen == SCR_MENU);
    wire show_vic  = (r_screen == SCR_VICTORY);

    wire in_vic_card = show_vic && (pix_x >= 10'd136) && (pix_x < 10'd504) &&
                       (pix_y >= 10'd198) && (pix_y < 10'd290);
    wire bd_vic_card = in_vic_card && (
                       (pix_x < 10'd138) || (pix_x >= 10'd502) ||
                       (pix_y < 10'd200) || (pix_y >= 10'd288));
    wire on_vic_hr   = show_vic && (pix_y == 10'd240) && (pix_x >= 10'd156) && (pix_x < 10'd484);

    wire in_menu_card = show_menu && (pix_x >= 10'd120) && (pix_x < 10'd520) &&
                        (pix_y >= 10'd132) && (pix_y < 10'd356);
    wire bd_menu_card = in_menu_card && (
                        (pix_x < 10'd122) || (pix_x >= 10'd518) ||
                        (pix_y < 10'd134) || (pix_y >= 10'd354));
    wire on_menu_hr   = show_menu && (pix_y == 10'd190) && (pix_x >= 10'd144) && (pix_x < 10'd496);

    // Master Menu Mode Buttons (TIMED 15R vs UNLIMITED)
    wire in_m_btn_t   = show_menu && VIEW_MASTER &&
                        (pix_x >= 10'd196) && (pix_x < 10'd336) && (pix_y >= 10'd204) && (pix_y < 10'd234);
    wire bd_m_btn_t   = in_m_btn_t && ((pix_x < 10'd198) || (pix_x >= 10'd334) || (pix_y < 10'd206) || (pix_y >= 10'd232));

    wire in_m_btn_u   = show_menu && VIEW_MASTER &&
                        (pix_x >= 10'd348) && (pix_x < 10'd488) && (pix_y >= 10'd204) && (pix_y < 10'd234);
    wire bd_m_btn_u   = in_m_btn_u && ((pix_x < 10'd350) || (pix_x >= 10'd486) || (pix_y < 10'd206) || (pix_y >= 10'd232));

    // Master Menu Start Button
    wire both_links_ok = r_link_ok_p1 && r_link_ok_p2;
    wire in_m_btn_go   = show_menu && VIEW_MASTER &&
                         (pix_x >= 10'd192) && (pix_x < 10'd448) && (pix_y >= 10'd274) && (pix_y < 10'd308);
    wire bd_m_btn_go   = in_m_btn_go && ((pix_x < 10'd194) || (pix_x >= 10'd446) || (pix_y < 10'd276) || (pix_y >= 10'd306));

    // Slave Menu Live Mode Pill
    wire in_s_mode_box = show_menu && !VIEW_MASTER &&
                         (pix_x >= 10'd192) && (pix_x < 10'd448) && (pix_y >= 10'd210) && (pix_y < 10'd240);
    wire bd_s_mode_box = in_s_mode_box && ((pix_x < 10'd194) || (pix_x >= 10'd446) || (pix_y < 10'd212) || (pix_y >= 10'd238));

    // -------------------------------------------------------------------------
    // 8. Info Bar Boxes, Fleet HP Pips & Bottom Bar Panels (zero division)
    // -------------------------------------------------------------------------
    // Info-Bar Phase Badge Box (x = 280..407, y = 6..24)
    wire in_phase_box = (pix_x >= 10'd280) && (pix_x < 10'd408) && (pix_y >= 10'd6) && (pix_y < 10'd24);
    wire bd_phase_box = in_phase_box && ((pix_x == 10'd280) || (pix_x == 10'd407) || (pix_y == 10'd6) || (pix_y == 10'd23));

    // P1 Fleet HP Bar: 7 bobbing blue pips at x = 16..127 (stride 16), y = 63..75
    wire [2:0] p1_pip_idx = (pix_x - 10'd16) >> 4; // 0..6
    wire       p1_pip_lit = ({1'b0, p1_pip_idx} < {1'b0, r_p1_hp});
    wire [9:0] p1_pip_y0  = (p1_pip_lit && (p1_pip_idx[0] ^ anim_frame[4])) ? 10'd63 : 10'd64;
    wire in_p1_hp_bar     = (pix_x >= 10'd16) && (pix_x < 10'd128) && (pix_x[3:0] < 4'd12) &&
                            (pix_y >= p1_pip_y0) && (pix_y < (p1_pip_y0 + 10'd12));
    wire p1_pip_hi        = in_p1_hp_bar && p1_pip_lit && (pix_y == p1_pip_y0);

    // P2 Fleet HP Bar: 7 bobbing red pips at x = 176..287 (stride 16), y = 63..75
    wire [2:0] p2_pip_idx = (pix_x - 10'd176) >> 4; // 0..6
    wire       p2_pip_lit = ({1'b0, p2_pip_idx} < {1'b0, r_p2_hp});
    wire [9:0] p2_pip_y0  = (p2_pip_lit && (p2_pip_idx[0] ^ anim_frame[4])) ? 10'd63 : 10'd64;
    wire in_p2_hp_bar     = (pix_x >= 10'd176) && (pix_x < 10'd288) && (pix_x[3:0] < 4'd12) &&
                            (pix_y >= p2_pip_y0) && (pix_y < (p2_pip_y0 + 10'd12));
    wire p2_pip_hi        = in_p2_hp_bar && p2_pip_lit && (pix_y == p2_pip_y0);

    // Info-Bar Live Status Pill (x = 328..539, y = 60..80)
    wire in_rnd_box = (pix_x >= 10'd328) && (pix_x < 10'd540) && (pix_y >= 10'd60) && (pix_y < 10'd80);
    wire bd_rnd_box = in_rnd_box && ((pix_x == 10'd328) || (pix_x == 10'd539) || (pix_y == 10'd60) || (pix_y == 10'd79));

    // Master Bottom Card Slot Boxes & Charge Box (y = 382..446)
    wire in_card0 = VIEW_MASTER && (pix_x >= 10'd24)  && (pix_x < 10'd216) && (pix_y >= 10'd382) && (pix_y < 10'd446);
    wire bd_card0 = in_card0 && ((pix_x < 10'd26) || (pix_x >= 10'd214) || (pix_y < 10'd384) || (pix_y >= 10'd444));

    wire in_card1 = VIEW_MASTER && (pix_x >= 10'd232) && (pix_x < 10'd424) && (pix_y >= 10'd382) && (pix_y < 10'd446);
    wire bd_card1 = in_card1 && ((pix_x < 10'd234) || (pix_x >= 10'd422) || (pix_y < 10'd384) || (pix_y >= 10'd444));

    wire in_chg_box = VIEW_MASTER && (pix_x >= 10'd440) && (pix_x < 10'd616) && (pix_y >= 10'd382) && (pix_y < 10'd446);
    wire bd_chg_box = in_chg_box && ((pix_x < 10'd442) || (pix_x >= 10'd614) || (pix_y < 10'd384) || (pix_y >= 10'd444));
    wire in_chg_p0  = VIEW_MASTER && (pix_x >= 10'd460) && (pix_x < 10'd520) && (pix_y >= 10'd412) && (pix_y < 10'd432);
    wire in_chg_p1  = VIEW_MASTER && (pix_x >= 10'd536) && (pix_x < 10'd596) && (pix_y >= 10'd412) && (pix_y < 10'd432);
    wire slots_full = (r_slot0 != SKILL_EMPTY) && (r_slot1 != SKILL_EMPTY);

    // Slave Placement Action Pills (y = 384..420)
    wire show_s_place_bar = !VIEW_MASTER && (r_screen == SCR_PLACEMENT) && r_link_ok_p1;
    wire in_sp_b0 = show_s_place_bar && (pix_x >= 10'd48)  && (pix_x < 10'd224) && (pix_y >= 10'd384) && (pix_y < 10'd420);
    wire bd_sp_b0 = in_sp_b0 && ((pix_x < 10'd50)  || (pix_x >= 10'd222) || (pix_y < 10'd386) || (pix_y >= 10'd418));

    wire in_sp_b1 = show_s_place_bar && (pix_x >= 10'd240) && (pix_x < 10'd400) && (pix_y >= 10'd384) && (pix_y < 10'd420);
    wire bd_sp_b1 = in_sp_b1 && ((pix_x < 10'd242) || (pix_x >= 10'd398) || (pix_y < 10'd386) || (pix_y >= 10'd418));

    wire in_sp_b2 = show_s_place_bar && (pix_x >= 10'd416) && (pix_x < 10'd592) && (pix_y >= 10'd384) && (pix_y < 10'd420);
    wire bd_sp_b2 = in_sp_b2 && ((pix_x < 10'd418) || (pix_x >= 10'd590) || (pix_y < 10'd386) || (pix_y >= 10'd418));

    // Slave General Banner Box (y = 384..438)
    wire in_s_ban = !VIEW_MASTER && !show_s_place_bar &&
                    (pix_x >= 10'd48) && (pix_x < 10'd592) && (pix_y >= 10'd384) && (pix_y < 10'd438);
    wire bd_s_ban = in_s_ban && ((pix_x < 10'd50) || (pix_x >= 10'd590) || (pix_y < 10'd386) || (pix_y >= 10'd436));

    // Bottom Left Coordinate / Role Badge Pill (x = 48..167, y = 454..474)
    wire in_foot_pill = (pix_x >= 10'd48) && (pix_x < 10'd168) && (pix_y >= 10'd454) && (pix_y < 10'd474);
    wire bd_foot_pill = in_foot_pill && ((pix_x == 10'd48) || (pix_x == 10'd167) || (pix_y == 10'd454) || (pix_y == 10'd473));

    // Freeze side strips beside P1 (x=88..93) and P2 (x=546..551)
    wire on_frz_p1_strip = (r_screen != SCR_MENU) && r_freeze_p1 && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) &&
                           (pix_x >= 10'd88) && (pix_x < 10'd94);
    wire on_frz_p2_strip = (r_screen != SCR_MENU) && r_freeze_p2 && (pix_y >= GRID_Y0) && (pix_y < GRID_Y1) &&
                           (pix_x >= 10'd546) && (pix_x < 10'd552);

    // -------------------------------------------------------------------------
    // 9. Shared 5x7 Text Overlay Engine (1x 8x8 cells & 2x 16x16 cells)
    // -------------------------------------------------------------------------
    function [6:0] dig_char;
        input [3:0] d;
        begin
            dig_char = 7'd48 + {3'd0, d};
        end
    endfunction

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

    wire [3:0] rnd_tens = (r_rounds_left >= 4'd10) ? 4'd1 : 4'd0;
    wire [3:0] rnd_ones = (r_rounds_left >= 4'd10) ? (r_rounds_left - 4'd10) : r_rounds_left;

    reg [6:0]  txt_char;
    reg [2:0]  txt_row;
    reg [2:0]  txt_col;
    reg        txt_en;
    reg [11:0] txt_color;

    wire [5:0] c16 = pix_x[9:4]; // 0..39 (16 px pitch)
    wire [6:0] c8  = pix_x[9:3]; // 0..79 ( 8 px pitch)

    // Centered Menu Title helper (x = 200..439, 15 chars x 16 px = 240 px)
    wire [9:0] mt_dx  = pix_x - 10'd200;
    wire [3:0] mt_ch  = mt_dx[7:4];

    // Centered Menu 1x row helper (relative to x = 144, 8 px pitch: cols 0..43)
    wire [9:0] m8_dx  = pix_x - 10'd144;
    wire [5:0] m8_c   = m8_dx[8:3];

    always @(*) begin
        txt_char  = 7'd32;
        txt_row   = 3'd0;
        txt_col   = 3'd7;
        txt_en    = 1'b0;
        txt_color = COL_WHITE;

        // =====================================================================
        // Zone A: 100 px Info Bar (y = 0..99)
        // =====================================================================
        // A1: Big 2x Game Title "BATTLESHIP PLUS" (y = 8..21, cols 1..15)
        if ((pix_y >= 10'd8) && (pix_y < 10'd22) && (c16 >= 6'd1) && (c16 <= 6'd15)) begin
            if ((pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en    = 1'b1;
                txt_row   = (pix_y - 10'd8) >> 1;
                txt_col   = pix_x[3:1] - 3'd1;
                txt_color = COL_AMBER;
                case (c16)
                    6'd1:  txt_char = "B"; 6'd2:  txt_char = "A"; 6'd3:  txt_char = "T";
                    6'd4:  txt_char = "T"; 6'd5:  txt_char = "L"; 6'd6:  txt_char = "E";
                    6'd7:  txt_char = "S"; 6'd8:  txt_char = "H"; 6'd9:  txt_char = "I";
                    6'd10: txt_char = "P"; 6'd12: txt_char = "P"; 6'd13: txt_char = "L";
                    6'd14: txt_char = "U"; 6'd15: txt_char = "S"; default: txt_char = " ";
                endcase
            end
        end
        // A1b: Phase Badge + Link Status (1x scale, y = 12..18, cols 36..67)
        else if ((pix_y >= 10'd12) && (pix_y < 10'd19) && (c8 >= 7'd36) && (c8 <= 7'd67)) begin
            if ((pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd12;
                txt_col = pix_x[2:0] - 3'd1;

                // Framed Phase Badge (cols 36..49 inside x=280..407)
                if (c8 <= 7'd49) begin
                    case (r_screen)
                        SCR_MENU: begin
                            txt_color = COL_WHITE;
                            case (c8)
                                7'd38: txt_char = "M"; 7'd39: txt_char = "A"; 7'd40: txt_char = "I"; 7'd41: txt_char = "N";
                                7'd43: txt_char = "M"; 7'd44: txt_char = "E"; 7'd45: txt_char = "N"; 7'd46: txt_char = "U";
                                default: txt_char = " ";
                            endcase
                        end
                        SCR_PLACEMENT: begin
                            txt_color = COL_CYAN;
                            case (c8)
                                7'd38: txt_char = "D"; 7'd39: txt_char = "E"; 7'd40: txt_char = "P"; 7'd41: txt_char = "L";
                                7'd42: txt_char = "O"; 7'd43: txt_char = "Y"; 7'd44: txt_char = "I"; 7'd45: txt_char = "N";
                                7'd46: txt_char = "G"; default: txt_char = " ";
                            endcase
                        end
                        SCR_BATTLE: begin
                            txt_color = (r_turn == TURN_P1) ? COL_CYAN : COL_AMBER;
                            case (c8)
                                7'd39: txt_char = "P";
                                7'd40: txt_char = (r_turn == TURN_P1) ? "1" : ((r_turn == TURN_P2) ? "2" : "-");
                                7'd42: txt_char = "T"; 7'd43: txt_char = "U"; 7'd44: txt_char = "R"; 7'd45: txt_char = "N";
                                default: txt_char = " ";
                            endcase
                        end
                        default: begin
                            txt_color = COL_AMBER;
                            case (c8)
                                7'd39: txt_char = "V"; 7'd40: txt_char = "I"; 7'd41: txt_char = "C"; 7'd42: txt_char = "T";
                                7'd43: txt_char = "O"; 7'd44: txt_char = "R"; 7'd45: txt_char = "Y"; 7'd46: txt_char = "!";
                                default: txt_char = " ";
                            endcase
                        end
                    endcase
                end
                // Link Status (cols 53..67)
                else if (c8 >= 7'd53) begin
                    if (VIEW_MASTER) begin
                        txt_color = (c8 <= 7'd56) ? COL_GRAY :
                                    ((c8 <= 7'd61) ? (r_link_ok_p1 ? COL_GREEN : COL_RED) :
                                                     (r_link_ok_p2 ? COL_GREEN : COL_RED));
                        case (c8)
                            7'd53: txt_char = "L"; 7'd54: txt_char = "N"; 7'd55: txt_char = "K";
                            7'd57: txt_char = "1"; 7'd58: txt_char = ":";
                            7'd59: txt_char = r_link_ok_p1 ? "O" : "-";
                            7'd60: txt_char = r_link_ok_p1 ? "K" : "-";
                            7'd62: txt_char = "2"; 7'd63: txt_char = ":";
                            7'd64: txt_char = r_link_ok_p2 ? "O" : "-";
                            7'd65: txt_char = r_link_ok_p2 ? "K" : "-";
                            default: txt_char = " ";
                        endcase
                    end else begin
                        txt_color = (c8 <= 7'd59) ? COL_GRAY : (r_link_ok_p1 ? COL_GREEN : COL_RED);
                        case (c8)
                            7'd55: txt_char = "L"; 7'd56: txt_char = "I"; 7'd57: txt_char = "N";
                            7'd58: txt_char = "K"; 7'd59: txt_char = ":";
                            7'd60: txt_char = r_link_ok_p1 ? "O" : "L";
                            7'd61: txt_char = r_link_ok_p1 ? "K" : "O";
                            7'd62: txt_char = r_link_ok_p1 ? " " : "S";
                            7'd63: txt_char = r_link_ok_p1 ? " " : "T";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
        end
        // A2: Group O & Member Student IDs Line (1x scale, y = 29..35, cols 2..67)
        //     Kuku Dompreh (5707231), Antoine Agu (5588504), Huiheng Li (5697826)
        else if ((pix_y >= 10'd29) && (pix_y < 10'd36) && (c8 >= 7'd2) && (c8 <= 7'd67)) begin
            if ((pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd29;
                txt_col = pix_x[2:0] - 3'd1;

                if (c8 <= 7'd48) begin
                    txt_color = (c8 <= 7'd6) ? COL_CYAN : COL_WHITE;
                    // "GRP-O | ID: 5707231 - 5588504 - 5697826"
                    case (c8)
                        7'd2:  txt_char = "G"; 7'd3:  txt_char = "R"; 7'd4:  txt_char = "P"; 7'd5:  txt_char = "-";
                        7'd6:  txt_char = "O"; 7'd8:  txt_char = "|";
                        7'd10: txt_char = "I"; 7'd11: txt_char = "D"; 7'd12: txt_char = ":";
                        7'd14: txt_char = "5"; 7'd15: txt_char = "7"; 7'd16: txt_char = "0"; 7'd17: txt_char = "7";
                        7'd18: txt_char = "2"; 7'd19: txt_char = "3"; 7'd20: txt_char = "1";
                        7'd22: txt_char = "-";
                        7'd24: txt_char = "5"; 7'd25: txt_char = "5"; 7'd26: txt_char = "8"; 7'd27: txt_char = "8";
                        7'd28: txt_char = "5"; 7'd29: txt_char = "0"; 7'd30: txt_char = "4";
                        7'd32: txt_char = "-";
                        7'd34: txt_char = "5"; 7'd35: txt_char = "6"; 7'd36: txt_char = "9"; 7'd37: txt_char = "7";
                        7'd38: txt_char = "8"; 7'd39: txt_char = "2"; 7'd40: txt_char = "6";
                        default: txt_char = " ";
                    endcase
                end else if (c8 >= 7'd53) begin
                    txt_color = COL_THEME;
                    if (VIEW_MASTER) begin
                        case (c8)
                            7'd54: txt_char = "M"; 7'd55: txt_char = "A"; 7'd56: txt_char = "S"; 7'd57: txt_char = "T";
                            7'd58: txt_char = "E"; 7'd59: txt_char = "R"; 7'd61: txt_char = "("; 7'd62: txt_char = "3";
                            7'd63: txt_char = "P"; 7'd64: txt_char = ")"; default: txt_char = " ";
                        endcase
                    end else if (!IS_P2) begin
                        case (c8)
                            7'd53: txt_char = "P"; 7'd54: txt_char = "1"; 7'd56: txt_char = "B"; 7'd57: txt_char = "L";
                            7'd58: txt_char = "U"; 7'd59: txt_char = "E"; 7'd61: txt_char = "("; 7'd62: txt_char = "A";
                            7'd63: txt_char = "-"; 7'd64: txt_char = "G"; 7'd65: txt_char = ")"; default: txt_char = " ";
                        endcase
                    end else begin
                        case (c8)
                            7'd53: txt_char = "P"; 7'd54: txt_char = "2"; 7'd56: txt_char = "R"; 7'd57: txt_char = "E";
                            7'd58: txt_char = "D"; 7'd60: txt_char = "("; 7'd61: txt_char = "H"; 7'd62: txt_char = "-";
                            7'd63: txt_char = "N"; 7'd64: txt_char = ")"; default: txt_char = " ";
                        endcase
                    end
                end
            end
        end
        // A3: Fleet HP Labels Line (1x scale, y = 48..54, cols 2..67)
        else if ((pix_y >= 10'd48) && (pix_y < 10'd55) && (c8 >= 7'd2) && (c8 <= 7'd67)) begin
            if ((pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd48;
                txt_col = pix_x[2:0] - 3'd1;

                if (c8 <= 7'd19) begin
                    txt_color = (c8 >= 7'd15) ? COL_FREEZE : COL_THEME_P1;
                    case (c8)
                        7'd2:  txt_char = "P"; 7'd3:  txt_char = "1"; 7'd5:  txt_char = "F";
                        7'd6:  txt_char = "L"; 7'd7:  txt_char = "E"; 7'd8:  txt_char = "E";
                        7'd9:  txt_char = "T"; 7'd11: txt_char = dig_char({1'b0, r_p1_hp});
                        7'd12: txt_char = "/"; 7'd13: txt_char = "7";
                        7'd15: txt_char = r_freeze_p1 ? "F" : " ";
                        7'd16: txt_char = r_freeze_p1 ? "R" : " ";
                        7'd17: txt_char = r_freeze_p1 ? "Z" : " ";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd22) && (c8 <= 7'd39)) begin
                    txt_color = (c8 >= 7'd35) ? COL_FREEZE : COL_THEME_P2;
                    case (c8)
                        7'd22: txt_char = "P"; 7'd23: txt_char = "2"; 7'd25: txt_char = "F";
                        7'd26: txt_char = "L"; 7'd27: txt_char = "E"; 7'd28: txt_char = "E";
                        7'd29: txt_char = "T"; 7'd31: txt_char = dig_char({1'b0, r_p2_hp});
                        7'd32: txt_char = "/"; 7'd33: txt_char = "7";
                        7'd35: txt_char = r_freeze_p2 ? "F" : " ";
                        7'd36: txt_char = r_freeze_p2 ? "R" : " ";
                        7'd37: txt_char = r_freeze_p2 ? "Z" : " ";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd42) && (c8 <= 7'd66)) begin
                    txt_color = r_easter_egg ? COL_AMBER : COL_GRAY;
                    if (r_easter_egg) begin
                        // "WARWICK ES2E3 - SPI+PWM"
                        case (c8)
                            7'd42: txt_char = "W"; 7'd43: txt_char = "A"; 7'd44: txt_char = "R"; 7'd45: txt_char = "W";
                            7'd46: txt_char = "I"; 7'd47: txt_char = "C"; 7'd48: txt_char = "K"; 7'd50: txt_char = "E";
                            7'd51: txt_char = "S"; 7'd52: txt_char = "2"; 7'd53: txt_char = "E"; 7'd54: txt_char = "3";
                            7'd56: txt_char = "S"; 7'd57: txt_char = "P"; 7'd58: txt_char = "I"; 7'd59: txt_char = "+";
                            7'd60: txt_char = "P"; 7'd61: txt_char = "W"; 7'd62: txt_char = "M"; default: txt_char = " ";
                        endcase
                    end else begin
                        // "SW0:SFX SW1:TILT SW2:CRT"
                        case (c8)
                            7'd42: txt_char = "S"; 7'd43: txt_char = "W"; 7'd44: txt_char = "0"; 7'd45: txt_char = ":";
                            7'd46: txt_char = "S"; 7'd47: txt_char = "F"; 7'd48: txt_char = "X";
                            7'd50: txt_char = "S"; 7'd51: txt_char = "W"; 7'd52: txt_char = "1"; 7'd53: txt_char = ":";
                            7'd54: txt_char = "T"; 7'd55: txt_char = "I"; 7'd56: txt_char = "L"; 7'd57: txt_char = "T";
                            7'd59: txt_char = "S"; 7'd60: txt_char = "W"; 7'd61: txt_char = "2"; 7'd62: txt_char = ":";
                            7'd63: txt_char = "C"; 7'd64: txt_char = "R"; 7'd65: txt_char = "T"; default: txt_char = " ";
                        endcase
                    end
                end
            end
        end
        // A4: Info Bar Framed Right Status Pill Text (1x scale, y = 67..73, cols 42..66)
        else if ((pix_y >= 10'd67) && (pix_y < 10'd74) && (c8 >= 7'd42) && (c8 <= 7'd66)) begin
            if ((pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd67;
                txt_col = pix_x[2:0] - 3'd1;
                case (r_screen)
                    SCR_MENU: begin
                        txt_color = COL_WHITE;
                        if (r_round_lim_en) begin
                            case (c8)
                                7'd46: txt_char = "M"; 7'd47: txt_char = "O"; 7'd48: txt_char = "D"; 7'd49: txt_char = "E";
                                7'd50: txt_char = ":"; 7'd52: txt_char = "T"; 7'd53: txt_char = "I"; 7'd54: txt_char = "M";
                                7'd55: txt_char = "E"; 7'd56: txt_char = "D"; 7'd58: txt_char = "1"; 7'd59: txt_char = "5";
                                7'd60: txt_char = "R"; default: txt_char = " ";
                            endcase
                        end else begin
                            case (c8)
                                7'd46: txt_char = "M"; 7'd47: txt_char = "O"; 7'd48: txt_char = "D"; 7'd49: txt_char = "E";
                                7'd50: txt_char = ":"; 7'd52: txt_char = "U"; 7'd53: txt_char = "N"; 7'd54: txt_char = "L";
                                7'd55: txt_char = "I"; 7'd56: txt_char = "M"; 7'd57: txt_char = "I"; 7'd58: txt_char = "T";
                                7'd59: txt_char = "E"; 7'd60: txt_char = "D"; default: txt_char = " ";
                            endcase
                        end
                    end
                    SCR_PLACEMENT: begin
                        txt_color = (c8 <= 7'd53) ? (r_p1_ready ? COL_GREEN : COL_GRAY) :
                                                    (r_p2_ready ? COL_GREEN : COL_GRAY);
                        case (c8)
                            7'd44: txt_char = "P"; 7'd45: txt_char = "1"; 7'd46: txt_char = ":";
                            7'd47: txt_char = r_p1_ready ? "R" : ".";
                            7'd48: txt_char = r_p1_ready ? "E" : ".";
                            7'd49: txt_char = r_p1_ready ? "A" : ".";
                            7'd50: txt_char = r_p1_ready ? "D" : ".";
                            7'd51: txt_char = r_p1_ready ? "Y" : ".";
                            7'd55: txt_char = "P"; 7'd56: txt_char = "2"; 7'd57: txt_char = ":";
                            7'd58: txt_char = r_p2_ready ? "R" : ".";
                            7'd59: txt_char = r_p2_ready ? "E" : ".";
                            7'd60: txt_char = r_p2_ready ? "A" : ".";
                            7'd61: txt_char = r_p2_ready ? "D" : ".";
                            7'd62: txt_char = r_p2_ready ? "Y" : ".";
                            default: txt_char = " ";
                        endcase
                    end
                    SCR_BATTLE: begin
                        txt_color = COL_WHITE;
                        if (r_round_lim_en) begin
                            case (c8)
                                7'd46: txt_char = "R"; 7'd47: txt_char = "O"; 7'd48: txt_char = "U";
                                7'd49: txt_char = "N"; 7'd50: txt_char = "D"; 7'd51: txt_char = "S";
                                7'd53: txt_char = "L"; 7'd54: txt_char = "E"; 7'd55: txt_char = "F";
                                7'd56: txt_char = "T"; 7'd57: txt_char = ":";
                                7'd59: txt_char = dig_char(rnd_tens);
                                7'd60: txt_char = dig_char(rnd_ones);
                                default: txt_char = " ";
                            endcase
                        end else begin
                            case (c8)
                                7'd47: txt_char = "U"; 7'd48: txt_char = "N"; 7'd49: txt_char = "L";
                                7'd50: txt_char = "I"; 7'd51: txt_char = "M"; 7'd52: txt_char = "I";
                                7'd53: txt_char = "T"; 7'd54: txt_char = "E"; 7'd55: txt_char = "D";
                                7'd57: txt_char = "M"; 7'd58: txt_char = "O"; 7'd59: txt_char = "D";
                                7'd60: txt_char = "E"; default: txt_char = " ";
                            endcase
                        end
                    end
                    default: begin
                        txt_color = COL_AMBER;
                        if (r_winner == WIN_DRAW) begin
                            case (c8)
                                7'd47: txt_char = "R"; 7'd48: txt_char = "E"; 7'd49: txt_char = "S";
                                7'd50: txt_char = "U"; 7'd51: txt_char = "L"; 7'd52: txt_char = "T";
                                7'd53: txt_char = ":"; 7'd55: txt_char = "D"; 7'd56: txt_char = "R";
                                7'd57: txt_char = "A"; 7'd58: txt_char = "W"; 7'd59: txt_char = "!";
                                default: txt_char = " ";
                            endcase
                        end else begin
                            case (c8)
                                7'd46: txt_char = "W"; 7'd47: txt_char = "I"; 7'd48: txt_char = "N";
                                7'd49: txt_char = "N"; 7'd50: txt_char = "E"; 7'd51: txt_char = "R";
                                7'd52: txt_char = ":"; 7'd54: txt_char = "P";
                                7'd55: txt_char = (r_winner == WIN_P1) ? "1" : "2";
                                7'd57: txt_char = "F"; 7'd58: txt_char = "L"; 7'd59: txt_char = "E";
                                7'd60: txt_char = "E"; 7'd61: txt_char = "T"; 7'd62: txt_char = "!";
                                default: txt_char = " ";
                            endcase
                        end
                    end
                endcase
            end
        end

        // =====================================================================
        // Zone C: Column Labels A..N (y = 105..111) with Active Aim Highlight
        // =====================================================================
        else if ((pix_y >= 10'd105) && (pix_y < 10'd112) && (pix_x >= GRID_X0) && (pix_x < GRID_X1)) begin
            if ((loc_x >= 5'd13) && (loc_x <= 5'd17)) begin
                txt_en    = 1'b1;
                txt_row   = pix_y - 10'd105;
                txt_col   = loc_x - 5'd13;
                txt_char  = 7'd65 + {3'd0, tile_col}; // 'A'..'N'
                txt_color = (aim_ui_en && (tile_col == r_aim_col)) ? COL_RETICLE :
                            ((tile_col < 4'd7) ? COL_THEME_P1 : COL_THEME_P2);
            end
        end

        // =====================================================================
        // Zone D: Row Labels 1..8 (left x=76..80 & right x=558..562)
        // =====================================================================
        else if ((pix_y >= GRID_Y0) && (pix_y < GRID_Y1) && (loc_y >= 5'd12) && (loc_y <= 5'd18) &&
                 (((pix_x >= 10'd76) && (pix_x <= 10'd80)) || ((pix_x >= 10'd558) && (pix_x <= 10'd562)))) begin
            txt_en   = 1'b1;
            txt_row  = loc_y - 5'd12;
            txt_char = 7'd49 + {4'd0, tile_row}; // '1'..'8'
            if (pix_x <= 10'd80) begin
                txt_col   = pix_x - 10'd76;
                txt_color = (aim_ui_en && (tile_row == r_aim_row)) ? COL_RETICLE : COL_THEME_P1;
            end else begin
                txt_col   = pix_x - 10'd558;
                txt_color = (aim_ui_en && (tile_row == r_aim_row)) ? COL_RETICLE : COL_THEME_P2;
            end
        end

        // =====================================================================
        // Zone V: Framed VICTORY Ribbon Overlay Text (centered on grid)
        // =====================================================================
        else if (show_vic && in_vic_card) begin
            // V1: Big 2x Winner Headline (y = 212..225, x = 200..439)
            if ((pix_y >= 10'd212) && (pix_y < 10'd226) && (pix_x >= 10'd200) && (pix_x < 10'd440)) begin
                if ((mt_dx[3:1] >= 3'd1) && (mt_dx[3:1] <= 3'd5)) begin
                    txt_en  = 1'b1;
                    txt_row = (pix_y - 10'd212) >> 1;
                    txt_col = mt_dx[3:1] - 3'd1;
                    if (r_winner == WIN_DRAW) begin
                        txt_color = COL_AMBER;
                        case (mt_ch)
                            4'd2:  txt_char = "M"; 4'd3:  txt_char = "A"; 4'd4:  txt_char = "T";
                            4'd5:  txt_char = "C"; 4'd6:  txt_char = "H"; 4'd8:  txt_char = "D";
                            4'd9:  txt_char = "R"; 4'd10: txt_char = "A"; 4'd11: txt_char = "W";
                            4'd12: txt_char = "!"; default: txt_char = " ";
                        endcase
                    end else begin
                        txt_color = (r_winner == WIN_P1) ? COL_THEME_P1 : COL_THEME_P2;
                        case (mt_ch)
                            4'd0:  txt_char = "C"; 4'd1:  txt_char = "A"; 4'd2:  txt_char = "P";
                            4'd3:  txt_char = "T"; 4'd4:  txt_char = "A"; 4'd5:  txt_char = "I";
                            4'd6:  txt_char = "N"; 4'd8:  txt_char = (r_winner == WIN_P1) ? "1" : "2";
                            4'd10: txt_char = "W"; 4'd11: txt_char = "I"; 4'd12: txt_char = "N";
                            4'd13: txt_char = "S"; 4'd14: txt_char = "!"; default: txt_char = " ";
                        endcase
                    end
                end
            end
            // V2: Final HP Summary Line (1x, y = 250..256)
            else if ((pix_y >= 10'd250) && (pix_y < 10'd257) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd250;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = (m8_c >= 6'd20 && m8_c <= 6'd25) ? COL_THEME_P1 :
                                ((m8_c >= 6'd28 && m8_c <= 6'd33) ? COL_THEME_P2 : COL_WHITE);
                    case (m8_c)
                        6'd10: txt_char = "F"; 6'd11: txt_char = "I"; 6'd12: txt_char = "N";
                        6'd13: txt_char = "A"; 6'd14: txt_char = "L"; 6'd16: txt_char = "H";
                        6'd17: txt_char = "P";
                        6'd20: txt_char = "P"; 6'd21: txt_char = "1"; 6'd22: txt_char = ":";
                        6'd23: txt_char = dig_char({1'b0, r_p1_hp}); 6'd24: txt_char = "/"; 6'd25: txt_char = "7";
                        6'd28: txt_char = "P"; 6'd29: txt_char = "2"; 6'd30: txt_char = ":";
                        6'd31: txt_char = dig_char({1'b0, r_p2_hp}); 6'd32: txt_char = "/"; 6'd33: txt_char = "7";
                        default: txt_char = " ";
                    endcase
                end
            end
            // V3: Return-to-Menu Prompt (1x, y = 270..276)
            else if ((pix_y >= 10'd270) && (pix_y < 10'd277) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd270;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = VIEW_MASTER ? COL_CYAN : COL_GRAY;
                    if (VIEW_MASTER) begin
                        case (m8_c)
                            6'd10: txt_char = "P"; 6'd11: txt_char = "R"; 6'd12: txt_char = "E";
                            6'd13: txt_char = "S"; 6'd14: txt_char = "S"; 6'd16: txt_char = "E";
                            6'd17: txt_char = "S"; 6'd18: txt_char = "C"; 6'd20: txt_char = "F";
                            6'd21: txt_char = "O"; 6'd22: txt_char = "R"; 6'd24: txt_char = "M";
                            6'd25: txt_char = "A"; 6'd26: txt_char = "I"; 6'd27: txt_char = "N";
                            6'd29: txt_char = "M"; 6'd30: txt_char = "E"; 6'd31: txt_char = "N";
                            6'd32: txt_char = "U"; default: txt_char = " ";
                        endcase
                    end else begin
                        case (m8_c)
                            6'd11: txt_char = "W"; 6'd12: txt_char = "A"; 6'd13: txt_char = "I";
                            6'd14: txt_char = "T"; 6'd16: txt_char = "F"; 6'd17: txt_char = "O";
                            6'd18: txt_char = "R"; 6'd20: txt_char = "M"; 6'd21: txt_char = "A";
                            6'd22: txt_char = "S"; 6'd23: txt_char = "T"; 6'd24: txt_char = "E";
                            6'd25: txt_char = "R"; 6'd27: txt_char = "R"; 6'd28: txt_char = "E";
                            6'd29: txt_char = "S"; 6'd30: txt_char = "E"; 6'd31: txt_char = "T";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
        end

        // =====================================================================
        // Zone M: Framed MENU Overlay Text (inside grid when SCR_MENU)
        // =====================================================================
        else if (show_menu && in_menu_card) begin
            // M1: Big 2x Title "BATTLESHIP PLUS" (y = 148..161, x = 200..439)
            if ((pix_y >= 10'd148) && (pix_y < 10'd162) && (pix_x >= 10'd200) && (pix_x < 10'd440)) begin
                if ((mt_dx[3:1] >= 3'd1) && (mt_dx[3:1] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = (pix_y - 10'd148) >> 1;
                    txt_col   = mt_dx[3:1] - 3'd1;
                    txt_color = COL_AMBER;
                    case (mt_ch)
                        4'd0:  txt_char = "B"; 4'd1:  txt_char = "A"; 4'd2:  txt_char = "T";
                        4'd3:  txt_char = "T"; 4'd4:  txt_char = "L"; 4'd5:  txt_char = "E";
                        4'd6:  txt_char = "S"; 4'd7:  txt_char = "H"; 4'd8:  txt_char = "I";
                        4'd9:  txt_char = "P"; 4'd11: txt_char = "P"; 4'd12: txt_char = "L";
                        4'd13: txt_char = "U"; 4'd14: txt_char = "S"; default: txt_char = " ";
                    endcase
                end
            end
            // M2: Subtitle line (1x, y = 174..180, x = 144..495)
            else if ((pix_y >= 10'd174) && (pix_y < 10'd181) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en  = 1'b1;
                    txt_row = pix_y - 10'd174;
                    txt_col = m8_dx[2:0] - 3'd1;
                    if (VIEW_MASTER) begin
                        txt_color = COL_CYAN;
                        case (m8_c)
                            6'd7:  txt_char = "1"; 6'd8:  txt_char = "4"; 6'd9:  txt_char = "X"; 6'd10: txt_char = "8";
                            6'd12: txt_char = "3"; 6'd13: txt_char = "-"; 6'd14: txt_char = "B"; 6'd15: txt_char = "O";
                            6'd16: txt_char = "A"; 6'd17: txt_char = "R"; 6'd18: txt_char = "D"; 6'd20: txt_char = "F";
                            6'd21: txt_char = "P"; 6'd22: txt_char = "G"; 6'd23: txt_char = "A"; 6'd25: txt_char = "N";
                            6'd26: txt_char = "A"; 6'd27: txt_char = "V"; 6'd28: txt_char = "A"; 6'd29: txt_char = "L";
                            6'd31: txt_char = "B"; 6'd32: txt_char = "A"; 6'd33: txt_char = "T"; 6'd34: txt_char = "T";
                            6'd35: txt_char = "L"; 6'd36: txt_char = "E"; default: txt_char = " ";
                        endcase
                    end else if (!IS_P2) begin
                        txt_color = COL_THEME_P1;
                        case (m8_c)
                            6'd7:  txt_char = "B"; 6'd8:  txt_char = "O"; 6'd9:  txt_char = "A"; 6'd10: txt_char = "R";
                            6'd11: txt_char = "D"; 6'd13: txt_char = "1"; 6'd14: txt_char = ":"; 6'd16: txt_char = "B";
                            6'd17: txt_char = "L"; 6'd18: txt_char = "U"; 6'd19: txt_char = "E"; 6'd21: txt_char = "F";
                            6'd22: txt_char = "L"; 6'd23: txt_char = "E"; 6'd24: txt_char = "E"; 6'd25: txt_char = "T";
                            6'd27: txt_char = "("; 6'd28: txt_char = "C"; 6'd29: txt_char = "O"; 6'd30: txt_char = "L";
                            6'd31: txt_char = "S"; 6'd33: txt_char = "A"; 6'd34: txt_char = "-"; 6'd35: txt_char = "G";
                            6'd36: txt_char = ")"; default: txt_char = " ";
                        endcase
                    end else begin
                        txt_color = COL_THEME_P2;
                        case (m8_c)
                            6'd7:  txt_char = "B"; 6'd8:  txt_char = "O"; 6'd9:  txt_char = "A"; 6'd10: txt_char = "R";
                            6'd11: txt_char = "D"; 6'd13: txt_char = "2"; 6'd14: txt_char = ":"; 6'd16: txt_char = "R";
                            6'd17: txt_char = "E"; 6'd18: txt_char = "D"; 6'd20: txt_char = "F"; 6'd21: txt_char = "L";
                            6'd22: txt_char = "E"; 6'd23: txt_char = "E"; 6'd24: txt_char = "T"; 6'd26: txt_char = "(";
                            6'd27: txt_char = "C"; 6'd28: txt_char = "O"; 6'd29: txt_char = "L"; 6'd30: txt_char = "S";
                            6'd32: txt_char = "H"; 6'd33: txt_char = "-"; 6'd34: txt_char = "N"; 6'd35: txt_char = ")";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
            // M3 (Master): Mode Row (y = 216..222)
            else if (VIEW_MASTER && (pix_y >= 10'd216) && (pix_y < 10'd223) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en  = 1'b1;
                    txt_row = pix_y - 10'd216;
                    txt_col = m8_dx[2:0] - 3'd1;
                    if (m8_c <= 6'd4) begin
                        txt_color = COL_GRAY;
                        case (m8_c)
                            6'd0: txt_char = "M"; 6'd1: txt_char = "O"; 6'd2: txt_char = "D";
                            6'd3: txt_char = "E"; 6'd4: txt_char = ":"; default: txt_char = " ";
                        endcase
                    end else if ((m8_c >= 6'd10) && (m8_c <= 6'd20)) begin
                        txt_color = r_round_lim_en ? COL_WHITE : COL_GRAY;
                        case (m8_c)
                            6'd10: txt_char = "T"; 6'd11: txt_char = "I"; 6'd12: txt_char = "M";
                            6'd13: txt_char = "E"; 6'd14: txt_char = "D"; 6'd16: txt_char = "(";
                            6'd17: txt_char = "1"; 6'd18: txt_char = "5"; 6'd19: txt_char = "R";
                            6'd20: txt_char = ")"; default: txt_char = " ";
                        endcase
                    end else if ((m8_c >= 6'd30) && (m8_c <= 6'd38)) begin
                        txt_color = !r_round_lim_en ? COL_WHITE : COL_GRAY;
                        case (m8_c)
                            6'd30: txt_char = "U"; 6'd31: txt_char = "N"; 6'd32: txt_char = "L";
                            6'd33: txt_char = "I"; 6'd34: txt_char = "M"; 6'd35: txt_char = "I";
                            6'd36: txt_char = "T"; 6'd37: txt_char = "E"; 6'd38: txt_char = "D";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
            // M3 (Slave): Live Mode Badge text (y = 222..228)
            else if (!VIEW_MASTER && (pix_y >= 10'd222) && (pix_y < 10'd229) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd222;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = COL_WHITE;
                    if (r_round_lim_en) begin
                        case (m8_c)
                            6'd13: txt_char = "M"; 6'd14: txt_char = "O"; 6'd15: txt_char = "D"; 6'd16: txt_char = "E";
                            6'd17: txt_char = ":"; 6'd19: txt_char = "T"; 6'd20: txt_char = "I"; 6'd21: txt_char = "M";
                            6'd22: txt_char = "E"; 6'd23: txt_char = "D"; 6'd25: txt_char = "("; 6'd26: txt_char = "1";
                            6'd27: txt_char = "5"; 6'd28: txt_char = "R"; 6'd29: txt_char = ")"; default: txt_char = " ";
                        endcase
                    end else begin
                        case (m8_c)
                            6'd14: txt_char = "M"; 6'd15: txt_char = "O"; 6'd16: txt_char = "D"; 6'd17: txt_char = "E";
                            6'd18: txt_char = ":"; 6'd20: txt_char = "U"; 6'd21: txt_char = "N"; 6'd22: txt_char = "L";
                            6'd23: txt_char = "I"; 6'd24: txt_char = "M"; 6'd25: txt_char = "I"; 6'd26: txt_char = "T";
                            6'd27: txt_char = "E"; 6'd28: txt_char = "D"; default: txt_char = " ";
                        endcase
                    end
                end
            end
            // M4 (Master): Link Health Line (y = 248..254)
            else if (VIEW_MASTER && (pix_y >= 10'd248) && (pix_y < 10'd255) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd248;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = (m8_c <= 6'd16) ? COL_GRAY :
                                ((m8_c <= 6'd24) ? (r_link_ok_p1 ? COL_GREEN : COL_RED) :
                                                   (r_link_ok_p2 ? COL_GREEN : COL_RED));
                    case (m8_c)
                        6'd11: txt_char = "L"; 6'd12: txt_char = "I"; 6'd13: txt_char = "N";
                        6'd14: txt_char = "K"; 6'd15: txt_char = "S"; 6'd16: txt_char = ":";
                        6'd19: txt_char = "P"; 6'd20: txt_char = "1"; 6'd21: txt_char = ":";
                        6'd22: txt_char = r_link_ok_p1 ? "O" : "-";
                        6'd23: txt_char = r_link_ok_p1 ? "K" : "-";
                        6'd27: txt_char = "P"; 6'd28: txt_char = "2"; 6'd29: txt_char = ":";
                        6'd30: txt_char = r_link_ok_p2 ? "O" : "-";
                        6'd31: txt_char = r_link_ok_p2 ? "K" : "-";
                        default: txt_char = " ";
                    endcase
                end
            end
            // M5 (Master): Start Button Text (y = 288..294)
            else if (VIEW_MASTER && (pix_y >= 10'd288) && (pix_y < 10'd295) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd288;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = both_links_ok ? COL_WHITE : COL_AMBER;
                    if (both_links_ok) begin
                        case (m8_c)
                            6'd12: txt_char = ">"; 6'd14: txt_char = "S"; 6'd15: txt_char = "T"; 6'd16: txt_char = "A";
                            6'd17: txt_char = "R"; 6'd18: txt_char = "T"; 6'd20: txt_char = "D"; 6'd21: txt_char = "E";
                            6'd22: txt_char = "P"; 6'd23: txt_char = "L"; 6'd24: txt_char = "O"; 6'd25: txt_char = "Y";
                            6'd26: txt_char = "M"; 6'd27: txt_char = "E"; 6'd28: txt_char = "N"; 6'd29: txt_char = "T";
                            6'd31: txt_char = "<"; default: txt_char = " ";
                        endcase
                    end else begin
                        case (m8_c)
                            6'd12: txt_char = "W"; 6'd13: txt_char = "A"; 6'd14: txt_char = "I"; 6'd15: txt_char = "T";
                            6'd16: txt_char = "I"; 6'd17: txt_char = "N"; 6'd18: txt_char = "G"; 6'd20: txt_char = "F";
                            6'd21: txt_char = "O"; 6'd22: txt_char = "R"; 6'd24: txt_char = "L"; 6'd25: txt_char = "I";
                            6'd26: txt_char = "N"; 6'd27: txt_char = "K"; 6'd28: txt_char = "S"; 6'd29: txt_char = ".";
                            6'd30: txt_char = "."; 6'd31: txt_char = "."; default: txt_char = " ";
                        endcase
                    end
                end
            end
            // M6 (Master): Hint / Easter Egg line (y = 326..332)
            else if (VIEW_MASTER && (pix_y >= 10'd326) && (pix_y < 10'd333) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd326;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = r_easter_egg ? (anim_frame[4] ? COL_AMBER : COL_CYAN) : COL_GRAY;
                    if (r_easter_egg) begin
                        // "GROUP O - SHAKE TO CAST SKILL!"
                        case (m8_c)
                            6'd7:  txt_char = "G"; 6'd8:  txt_char = "R"; 6'd9:  txt_char = "O"; 6'd10: txt_char = "U";
                            6'd11: txt_char = "P"; 6'd13: txt_char = "O"; 6'd15: txt_char = "-"; 6'd17: txt_char = "S";
                            6'd18: txt_char = "H"; 6'd19: txt_char = "A"; 6'd20: txt_char = "K"; 6'd21: txt_char = "E";
                            6'd23: txt_char = "T"; 6'd24: txt_char = "O"; 6'd26: txt_char = "C"; 6'd27: txt_char = "A";
                            6'd28: txt_char = "S"; 6'd29: txt_char = "T"; 6'd31: txt_char = "S"; 6'd32: txt_char = "K";
                            6'd33: txt_char = "I"; 6'd34: txt_char = "L"; 6'd35: txt_char = "L"; 6'd36: txt_char = "!";
                            default: txt_char = " ";
                        endcase
                    end else begin
                        case (m8_c)
                            6'd7:  txt_char = "M"; 6'd8:  txt_char = "/"; 6'd9:  txt_char = "B"; 6'd10: txt_char = "T";
                            6'd11: txt_char = "N"; 6'd12: txt_char = "L"; 6'd13: txt_char = ":"; 6'd15: txt_char = "M";
                            6'd16: txt_char = "O"; 6'd17: txt_char = "D"; 6'd18: txt_char = "E";
                            6'd22: txt_char = "E"; 6'd23: txt_char = "N"; 6'd24: txt_char = "T"; 6'd25: txt_char = "E";
                            6'd26: txt_char = "R"; 6'd27: txt_char = "/"; 6'd28: txt_char = "C"; 6'd29: txt_char = ":";
                            6'd31: txt_char = "S"; 6'd32: txt_char = "T"; 6'd33: txt_char = "A"; 6'd34: txt_char = "R";
                            6'd35: txt_char = "T"; default: txt_char = " ";
                        endcase
                    end
                end
            end
            // M4 (Slave): Controls Line 1 (y = 260..266)
            else if (!VIEW_MASTER && (pix_y >= 10'd260) && (pix_y < 10'd267) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd260;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = COL_GREEN;
                    case (m8_c)
                        6'd7:  txt_char = "W"; 6'd8:  txt_char = "A"; 6'd9:  txt_char = "S"; 6'd10: txt_char = "D";
                        6'd11: txt_char = "/"; 6'd12: txt_char = "B"; 6'd13: txt_char = "T"; 6'd14: txt_char = "N";
                        6'd15: txt_char = "/"; 6'd16: txt_char = "T"; 6'd17: txt_char = "I"; 6'd18: txt_char = "L";
                        6'd19: txt_char = "T"; 6'd20: txt_char = ":"; 6'd22: txt_char = "M"; 6'd23: txt_char = "O";
                        6'd24: txt_char = "V"; 6'd25: txt_char = "E";
                        6'd28: txt_char = "R"; 6'd29: txt_char = ":"; 6'd31: txt_char = "R"; 6'd32: txt_char = "O";
                        6'd33: txt_char = "T"; 6'd34: txt_char = "A"; 6'd35: txt_char = "T"; 6'd36: txt_char = "E";
                        default: txt_char = " ";
                    endcase
                end
            end
            // M5 (Slave): Controls Line 2 (y = 278..284)
            else if (!VIEW_MASTER && (pix_y >= 10'd278) && (pix_y < 10'd285) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd278;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = COL_AMBER;
                    case (m8_c)
                        6'd7:  txt_char = "1"; 6'd8:  txt_char = "-"; 6'd9:  txt_char = "3"; 6'd10: txt_char = "/";
                        6'd11: txt_char = "T"; 6'd12: txt_char = "A"; 6'd13: txt_char = "B"; 6'd14: txt_char = ":";
                        6'd16: txt_char = "S"; 6'd17: txt_char = "H"; 6'd18: txt_char = "I"; 6'd19: txt_char = "P";
                        6'd22: txt_char = "S"; 6'd23: txt_char = "P"; 6'd24: txt_char = "A"; 6'd25: txt_char = "C";
                        6'd26: txt_char = "E"; 6'd27: txt_char = ":"; 6'd29: txt_char = "O"; 6'd30: txt_char = "K";
                        6'd31: txt_char = "/"; 6'd32: txt_char = "F"; 6'd33: txt_char = "I"; 6'd34: txt_char = "R";
                        6'd35: txt_char = "E"; default: txt_char = " ";
                    endcase
                end
            end
            // M6 (Slave): Bottom Status Line (y = 316..322)
            else if (!VIEW_MASTER && (pix_y >= 10'd316) && (pix_y < 10'd323) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en    = 1'b1;
                    txt_row   = pix_y - 10'd316;
                    txt_col   = m8_dx[2:0] - 3'd1;
                    txt_color = r_link_ok_p1 ? COL_GRAY : COL_RED;
                    if (r_link_ok_p1) begin
                        case (m8_c)
                            6'd11: txt_char = "C"; 6'd12: txt_char = "O"; 6'd13: txt_char = "N"; 6'd14: txt_char = "F";
                            6'd15: txt_char = "I"; 6'd16: txt_char = "G"; 6'd17: txt_char = "U"; 6'd18: txt_char = "R";
                            6'd19: txt_char = "E"; 6'd21: txt_char = "O"; 6'd22: txt_char = "N"; 6'd24: txt_char = "M";
                            6'd25: txt_char = "A"; 6'd26: txt_char = "S"; 6'd27: txt_char = "T"; 6'd28: txt_char = "E";
                            6'd29: txt_char = "R"; 6'd30: txt_char = "."; 6'd31: txt_char = "."; 6'd32: txt_char = ".";
                            default: txt_char = " ";
                        endcase
                    end else begin
                        case (m8_c)
                            6'd10: txt_char = "L"; 6'd11: txt_char = "I"; 6'd12: txt_char = "N"; 6'd13: txt_char = "K";
                            6'd15: txt_char = "L"; 6'd16: txt_char = "O"; 6'd17: txt_char = "S"; 6'd18: txt_char = "T";
                            6'd20: txt_char = "-"; 6'd22: txt_char = "C"; 6'd23: txt_char = "H"; 6'd24: txt_char = "E";
                            6'd25: txt_char = "C"; 6'd26: txt_char = "K"; 6'd28: txt_char = "C"; 6'd29: txt_char = "A";
                            6'd30: txt_char = "B"; 6'd31: txt_char = "L"; 6'd32: txt_char = "E";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
        end

        // =====================================================================
        // Zone S: On-Ship Class Labels (BB / CR / PB) on Grid
        // =====================================================================
        else if (in_ship_tag_box && (loc_y >= 5'd12) && (loc_y <= 5'd18)) begin
            if ((loc_x >= 5'd10) && (loc_x <= 5'd14)) begin
                txt_en    = 1'b1;
                txt_row   = loc_y - 5'd12;
                txt_col   = loc_x - 5'd10;
                txt_char  = (tile_ship_idx == SHIP_BB) ? "B" : ((tile_ship_idx == SHIP_CR) ? "C" : "P");
                txt_color = tile_ship_alive ? COL_AMBER : COL_GRAY;
            end else if ((loc_x >= 5'd17) && (loc_x <= 5'd21)) begin
                txt_en    = 1'b1;
                txt_row   = loc_y - 5'd12;
                txt_col   = loc_x - 5'd17;
                txt_char  = (tile_ship_idx == SHIP_CR) ? "R" : "B";
                txt_color = tile_ship_alive ? COL_AMBER : COL_GRAY;
            end
        end

        // =====================================================================
        // Zone E: Bottom Bar (y = 372..479)
        // =====================================================================
        else if (VIEW_MASTER) begin
            // Master Slot 1 / Slot 2 / Charge Headers (1x, y = 390..396)
            if ((pix_y >= 10'd390) && (pix_y < 10'd397) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en    = 1'b1;
                txt_row   = pix_y - 10'd390;
                txt_col   = pix_x[2:0] - 3'd1;
                txt_color = COL_GRAY;
                if ((c8 >= 7'd5) && (c8 <= 7'd14)) begin
                    case (c8)
                        7'd5:  txt_char = "["; 7'd6:  txt_char = "1"; 7'd7:  txt_char = "]";
                        7'd9:  txt_char = "S"; 7'd10: txt_char = "L"; 7'd11: txt_char = "O";
                        7'd12: txt_char = "T"; 7'd13: txt_char = " "; 7'd14: txt_char = "1";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd31) && (c8 <= 7'd40)) begin
                    case (c8)
                        7'd31: txt_char = "["; 7'd32: txt_char = "2"; 7'd33: txt_char = "]";
                        7'd35: txt_char = "S"; 7'd36: txt_char = "L"; 7'd37: txt_char = "O";
                        7'd38: txt_char = "T"; 7'd39: txt_char = " "; 7'd40: txt_char = "2";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd57) && (c8 <= 7'd70)) begin
                    txt_color = COL_WHITE;
                    case (c8)
                        7'd57: txt_char = "C"; 7'd58: txt_char = "H"; 7'd59: txt_char = "A";
                        7'd60: txt_char = "R"; 7'd61: txt_char = "G"; 7'd62: txt_char = "E";
                        7'd63: txt_char = ":";
                        7'd65: txt_char = slots_full ? "F" : (r_charge_cnt ? "1" : "0");
                        7'd66: txt_char = slots_full ? "U" : "/";
                        7'd67: txt_char = slots_full ? "L" : "2";
                        7'd68: txt_char = slots_full ? "L" : " ";
                        default: txt_char = " ";
                    endcase
                end
            end
            // Master Skill Card Names (2x scale, y = 412..425)
            else if ((pix_y >= 10'd412) && (pix_y < 10'd426) && (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = (pix_y - 10'd412) >> 1;
                txt_col = pix_x[3:1] - 3'd1;
                if ((c16 >= 6'd3) && (c16 <= 6'd10)) begin
                    txt_char  = skill_char(r_slot0, c16 - 6'd3);
                    txt_color = skill_color(r_slot0);
                end else if ((c16 >= 6'd16) && (c16 <= 6'd23)) begin
                    txt_char  = skill_char(r_slot1, c16 - 6'd16);
                    txt_color = skill_color(r_slot1);
                end
            end
            // Master Footer Pill + Keybind Legend (1x scale, y = 461..467)
            else if ((pix_y >= 10'd461) && (pix_y < 10'd468) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd461;
                txt_col = pix_x[2:0] - 3'd1;
                if ((c8 >= 7'd7) && (c8 <= 7'd19)) begin
                    txt_color = COL_THEME_M;
                    case (c8)
                        7'd8:  txt_char = "3"; 7'd9:  txt_char = "P"; 7'd11: txt_char = "M";
                        7'd12: txt_char = "A"; 7'd13: txt_char = "S"; 7'd14: txt_char = "T";
                        7'd15: txt_char = "E"; 7'd16: txt_char = "R"; default: txt_char = " ";
                    endcase
                end else begin
                    txt_color = COL_GRAY;
                    case (c8)
                        7'd23: txt_char = "M"; 7'd24: txt_char = ":"; 7'd25: txt_char = "M"; 7'd26: txt_char = "O";
                        7'd27: txt_char = "D"; 7'd28: txt_char = "E";
                        7'd31: txt_char = "E"; 7'd32: txt_char = "N"; 7'd33: txt_char = "T"; 7'd34: txt_char = ":";
                        7'd35: txt_char = "S"; 7'd36: txt_char = "T"; 7'd37: txt_char = "A"; 7'd38: txt_char = "R";
                        7'd39: txt_char = "T";
                        7'd42: txt_char = "1"; 7'd43: txt_char = "/"; 7'd44: txt_char = "2"; 7'd45: txt_char = "/";
                        7'd46: txt_char = "S"; 7'd47: txt_char = "H"; 7'd48: txt_char = "K"; 7'd49: txt_char = ":";
                        7'd50: txt_char = "C"; 7'd51: txt_char = "A"; 7'd52: txt_char = "S"; 7'd53: txt_char = "T";
                        7'd56: txt_char = "E"; 7'd57: txt_char = "S"; 7'd58: txt_char = "C"; 7'd59: txt_char = ":";
                        7'd60: txt_char = "R"; 7'd61: txt_char = "E"; 7'd62: txt_char = "S"; 7'd63: txt_char = "E";
                        7'd64: txt_char = "T"; default: txt_char = " ";
                    endcase
                end
            end
        end else begin
            // Slave PLACEMENT Action Button Labels (1x scale, y = 399..405)
            if (show_s_place_bar && (pix_y >= 10'd399) && (pix_y < 10'd406) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd399;
                txt_col = pix_x[2:0] - 3'd1;
                if ((c8 >= 7'd8) && (c8 <= 7'd25)) begin
                    txt_color = COL_WHITE;
                    case (c8)
                        7'd10: txt_char = "["; 7'd11: txt_char = "1"; 7'd12: txt_char = "-"; 7'd13: txt_char = "3";
                        7'd14: txt_char = "]"; 7'd16: txt_char = "S"; 7'd17: txt_char = "H"; 7'd18: txt_char = "I";
                        7'd19: txt_char = "P"; 7'd20: txt_char = ":";
                        7'd22: txt_char = (r_sel_ship == SHIP_BB) ? "B" : ((r_sel_ship == SHIP_CR) ? "C" : "P");
                        7'd23: txt_char = (r_sel_ship == SHIP_CR) ? "R" : "B";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd32) && (c8 <= 7'd48)) begin
                    txt_color = COL_CYAN;
                    case (c8)
                        7'd33: txt_char = "["; 7'd34: txt_char = "R"; 7'd35: txt_char = "]";
                        7'd37: txt_char = "R"; 7'd38: txt_char = "O"; 7'd39: txt_char = "T";
                        7'd40: txt_char = "A"; 7'd41: txt_char = "T"; 7'd42: txt_char = "E";
                        7'd44: txt_char = "9"; 7'd45: txt_char = "0"; default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd54) && (c8 <= 7'd72)) begin
                    txt_color = r_local_ready ? COL_WHITE : COL_GREEN;
                    if (r_local_ready) begin
                        case (c8)
                            7'd55: txt_char = "R"; 7'd56: txt_char = "E"; 7'd57: txt_char = "A"; 7'd58: txt_char = "D";
                            7'd59: txt_char = "Y"; 7'd61: txt_char = "-"; 7'd63: txt_char = "L"; 7'd64: txt_char = "O";
                            7'd65: txt_char = "C"; 7'd66: txt_char = "K"; 7'd67: txt_char = "E"; 7'd68: txt_char = "D";
                            7'd69: txt_char = "!"; default: txt_char = " ";
                        endcase
                    end else begin
                        case (c8)
                            7'd56: txt_char = "["; 7'd57: txt_char = "S"; 7'd58: txt_char = "P"; 7'd59: txt_char = "A";
                            7'd60: txt_char = "C"; 7'd61: txt_char = "E"; 7'd62: txt_char = "]"; 7'd64: txt_char = "R";
                            7'd65: txt_char = "E"; 7'd66: txt_char = "A"; 7'd67: txt_char = "D"; 7'd68: txt_char = "Y";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
            // Slave Placement Sub-Status Line (1x, y = 431..437)
            else if (show_s_place_bar && (pix_y >= 10'd431) && (pix_y < 10'd438) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en    = 1'b1;
                txt_row   = pix_y - 10'd431;
                txt_col   = pix_x[2:0] - 3'd1;
                if (r_place_err_flash && !r_local_ready) begin
                    txt_color = COL_RED;
                    case (c8)
                        7'd18: txt_char = "B"; 7'd19: txt_char = "L"; 7'd20: txt_char = "O"; 7'd21: txt_char = "C";
                        7'd22: txt_char = "K"; 7'd23: txt_char = "E"; 7'd24: txt_char = "D"; 7'd25: txt_char = "!";
                        7'd27: txt_char = "O"; 7'd28: txt_char = "U"; 7'd29: txt_char = "T"; 7'd31: txt_char = "O";
                        7'd32: txt_char = "F"; 7'd34: txt_char = "Z"; 7'd35: txt_char = "O"; 7'd36: txt_char = "N";
                        7'd37: txt_char = "E"; 7'd39: txt_char = "O"; 7'd40: txt_char = "R"; 7'd42: txt_char = "O";
                        7'd43: txt_char = "V"; 7'd44: txt_char = "E"; 7'd45: txt_char = "R"; 7'd46: txt_char = "L";
                        7'd47: txt_char = "A"; 7'd48: txt_char = "P"; 7'd49: txt_char = "!"; default: txt_char = " ";
                    endcase
                end else if (r_local_ready) begin
                    txt_color = COL_GREEN;
                    case (c8)
                        7'd21: txt_char = "F"; 7'd22: txt_char = "L"; 7'd23: txt_char = "E"; 7'd24: txt_char = "E";
                        7'd25: txt_char = "T"; 7'd27: txt_char = "L"; 7'd28: txt_char = "O"; 7'd29: txt_char = "C";
                        7'd30: txt_char = "K"; 7'd31: txt_char = "E"; 7'd32: txt_char = "D"; 7'd34: txt_char = "-";
                        7'd36: txt_char = "W"; 7'd37: txt_char = "A"; 7'd38: txt_char = "I"; 7'd39: txt_char = "T";
                        7'd40: txt_char = "I"; 7'd41: txt_char = "N"; 7'd42: txt_char = "G"; 7'd44: txt_char = "F";
                        7'd45: txt_char = "O"; 7'd46: txt_char = "R"; 7'd48: txt_char = "O"; 7'd49: txt_char = "P";
                        7'd50: txt_char = "P"; 7'd51: txt_char = "O"; 7'd52: txt_char = "N"; 7'd53: txt_char = "E";
                        7'd54: txt_char = "N"; 7'd55: txt_char = "T"; 7'd56: txt_char = "."; 7'd57: txt_char = ".";
                        7'd58: txt_char = "."; default: txt_char = " ";
                    endcase
                end else begin
                    txt_color = COL_GRAY;
                    case (c8)
                        7'd18: txt_char = "W"; 7'd19: txt_char = "A"; 7'd20: txt_char = "S"; 7'd21: txt_char = "D";
                        7'd22: txt_char = "/"; 7'd23: txt_char = "B"; 7'd24: txt_char = "T"; 7'd25: txt_char = "N";
                        7'd26: txt_char = "/"; 7'd27: txt_char = "T"; 7'd28: txt_char = "I"; 7'd29: txt_char = "L";
                        7'd30: txt_char = "T"; 7'd31: txt_char = ":"; 7'd33: txt_char = "M"; 7'd34: txt_char = "O";
                        7'd35: txt_char = "V"; 7'd36: txt_char = "E";
                        7'd41: txt_char = "S"; 7'd42: txt_char = "P"; 7'd43: txt_char = "A"; 7'd44: txt_char = "C";
                        7'd45: txt_char = "E"; 7'd46: txt_char = "/"; 7'd47: txt_char = "B"; 7'd48: txt_char = "T";
                        7'd49: txt_char = "N"; 7'd50: txt_char = "C"; 7'd51: txt_char = ":"; 7'd53: txt_char = "R";
                        7'd54: txt_char = "E"; 7'd55: txt_char = "A"; 7'd56: txt_char = "D"; 7'd57: txt_char = "Y";
                        default: txt_char = " ";
                    endcase
                end
            end
            // Slave General Event Banner / Turn Status (2x scale, y = 404..417)
            else if (!show_s_place_bar && (pix_y >= 10'd404) && (pix_y < 10'd418) &&
                     (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = (pix_y - 10'd404) >> 1;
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
                end else if (r_screen == SCR_BATTLE) begin
                    if (my_turn_now) begin
                        txt_color = COL_RETICLE;
                        case (c16)
                            6'd11: txt_char = "Y"; 6'd12: txt_char = "O"; 6'd13: txt_char = "U"; 6'd14: txt_char = "R";
                            6'd16: txt_char = "T"; 6'd17: txt_char = "U"; 6'd18: txt_char = "R"; 6'd19: txt_char = "N";
                            6'd21: txt_char = "-"; 6'd23: txt_char = "F"; 6'd24: txt_char = "I"; 6'd25: txt_char = "R";
                            6'd26: txt_char = "E"; 6'd27: txt_char = "!"; default: txt_char = " ";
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
                end else if (r_screen == SCR_VICTORY) begin
                    txt_color = COL_AMBER;
                    if (r_winner == WIN_DRAW) begin
                        case (c16)
                            6'd13: txt_char = "M"; 6'd14: txt_char = "A"; 6'd15: txt_char = "T"; 6'd16: txt_char = "C";
                            6'd17: txt_char = "H"; 6'd19: txt_char = "D"; 6'd20: txt_char = "R"; 6'd21: txt_char = "A";
                            6'd22: txt_char = "W"; 6'd23: txt_char = "!"; default: txt_char = " ";
                        endcase
                    end else begin
                        case (c16)
                            6'd11: txt_char = "V"; 6'd12: txt_char = "I"; 6'd13: txt_char = "C"; 6'd14: txt_char = "T";
                            6'd15: txt_char = "O"; 6'd16: txt_char = "R"; 6'd17: txt_char = "Y"; 6'd19: txt_char = "-";
                            6'd21: txt_char = "P"; 6'd22: txt_char = (r_winner == WIN_P1) ? "1" : "2";
                            6'd24: txt_char = "W"; 6'd25: txt_char = "I"; 6'd26: txt_char = "N"; 6'd27: txt_char = "S";
                            6'd28: txt_char = "!"; default: txt_char = " ";
                        endcase
                    end
                end else begin
                    txt_color = COL_GRAY;
                    case (c16)
                        6'd12: txt_char = "S"; 6'd13: txt_char = "T"; 6'd14: txt_char = "A"; 6'd15: txt_char = "N";
                        6'd16: txt_char = "D"; 6'd17: txt_char = "B"; 6'd18: txt_char = "Y"; 6'd20: txt_char = "-";
                        6'd22: txt_char = "W"; 6'd23: txt_char = "A"; 6'd24: txt_char = "I"; 6'd25: txt_char = "T";
                        default: txt_char = " ";
                    endcase
                end
            end
            // Slave Footer Pill (Aim Coords / Board ID) + Keybind Legend (1x, y = 461..467)
            else if ((pix_y >= 10'd461) && (pix_y < 10'd468) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en  = 1'b1;
                txt_row = pix_y - 10'd461;
                txt_col = pix_x[2:0] - 3'd1;
                if ((c8 >= 7'd7) && (c8 <= 7'd19)) begin
                    txt_color = (r_screen == SCR_BATTLE) ? COL_RETICLE : COL_THEME;
                    if (r_screen == SCR_BATTLE) begin
                        case (c8)
                            7'd8:  txt_char = "A"; 7'd9:  txt_char = "I"; 7'd10: txt_char = "M"; 7'd11: txt_char = ":";
                            7'd13: txt_char = 7'd65 + {3'd0, r_aim_col};
                            7'd14: txt_char = "-";
                            7'd15: txt_char = "0";
                            7'd16: txt_char = 7'd49 + {4'd0, r_aim_row};
                            default: txt_char = " ";
                        endcase
                    end else begin
                        case (c8)
                            7'd8:  txt_char = "B"; 7'd9:  txt_char = "O"; 7'd10: txt_char = "A"; 7'd11: txt_char = "R";
                            7'd12: txt_char = "D"; 7'd14: txt_char = IS_P2 ? "2" : "1";
                            7'd16: txt_char = "P"; 7'd17: txt_char = IS_P2 ? "2" : "1";
                            default: txt_char = " ";
                        endcase
                    end
                end else begin
                    txt_color = COL_GRAY;
                    case (c8)
                        7'd24: txt_char = "W"; 7'd25: txt_char = "A"; 7'd26: txt_char = "S"; 7'd27: txt_char = "D";
                        7'd28: txt_char = "/"; 7'd29: txt_char = "B"; 7'd30: txt_char = "T"; 7'd31: txt_char = "N";
                        7'd32: txt_char = ":"; 7'd33: txt_char = "M"; 7'd34: txt_char = "O"; 7'd35: txt_char = "V";
                        7'd36: txt_char = "E";
                        7'd39: txt_char = "R"; 7'd40: txt_char = ":"; 7'd41: txt_char = "R"; 7'd42: txt_char = "O";
                        7'd43: txt_char = "T";
                        7'd46: txt_char = "S"; 7'd47: txt_char = "P"; 7'd48: txt_char = "A"; 7'd49: txt_char = "C";
                        7'd50: txt_char = "E"; 7'd51: txt_char = "/"; 7'd52: txt_char = "C"; 7'd53: txt_char = ":";
                        7'd54: txt_char = "O"; 7'd55: txt_char = "K"; 7'd56: txt_char = "/"; 7'd57: txt_char = "F";
                        7'd58: txt_char = "I"; 7'd59: txt_char = "R"; 7'd60: txt_char = "E";
                        default: txt_char = " ";
                    endcase
                end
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
    // 10. Final Pixel Color Compositor, CRT Filter & 1-Cycle Registered Output
    // -------------------------------------------------------------------------
    reg [11:0] rgb_comb;

    always @(*) begin
        rgb_comb = COL_BG_MARGIN;

        if (pix_y < INFO_H) begin
            // Exact 100 px tall ES2E3 Info Bar (y = 0..99)
            rgb_comb = COL_BG_INFO;
            if ((pix_y <= 10'd1) || (pix_y >= 10'd98)) begin
                rgb_comb = COL_THEME;
            end else if (on_radar_rim) begin
                rgb_comb = COL_THEME;
            end else if (on_radar_blip) begin
                rgb_comb = COL_AMBER;
            end else if (on_radar_beam) begin
                rgb_comb = COL_RADAR_BEAM;
            end else if (on_radar_ring) begin
                rgb_comb = COL_RADAR_RING;
            end else if (in_radar_disc) begin
                rgb_comb = COL_RADAR_BG;
            end else if (in_info_wave) begin
                rgb_comb = on_info_wave_hi ? COL_THEME : COL_BORDER_DIM;
            end else if (bd_phase_box) begin
                rgb_comb = (r_screen == SCR_BATTLE && !VIEW_MASTER && my_turn_now && anim_frame[4]) ? COL_RETICLE : COL_THEME;
            end else if (in_phase_box) begin
                rgb_comb = COL_PANEL_IN;
            end else if (bd_rnd_box) begin
                rgb_comb = r_easter_egg ? COL_AMBER : COL_BORDER_UI;
            end else if (in_rnd_box) begin
                rgb_comb = COL_PANEL_IN;
            end else if (p1_pip_hi) begin
                rgb_comb = COL_P1_HI;
            end else if (in_p1_hp_bar) begin
                rgb_comb = p1_pip_lit ? COL_THEME_P1 : 12'h123;
            end else if (p2_pip_hi) begin
                rgb_comb = COL_P2_HI;
            end else if (in_p2_hp_bar) begin
                rgb_comb = p2_pip_lit ? COL_THEME_P2 : 12'h311;
            end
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
