`timescale 1ns / 1ps

// module: top_io_bench
// purpose: standalone single-board Nexys 4 DDR bench-test harness for Phase 4
//          (PS/2 keyboard + 640x480 @ 60 Hz VGA bring-up without needing 3 boards).
//          - LED[7:0]:  last PS/2 scancode byte
//          - LED[8]:    event banner active
//          - LED[9]:    sonar_det toggle
//          - LED[10]:   MMCM locked
//          - LED[11]:   sticky PS/2 parity/frame error flag
//          - LED[15:12]: wrapping counter of decoded key presses (proves single-pulse)
//          - Keyboard: WASD/Arrows move aim reticle, Space/Enter cycles tile mark,
//                      1/2 cycle skill slots, 3 toggles Sonar DETECTED/CLEAR,
//                      R toggles Freeze badges, M cycles Slave banner, Esc resets scene.

module top_io_bench #(
    parameter [0:0] VIEW_MASTER = 1'b1
)(
    input  wire        clk,
    input  wire        rst_n,

    input  wire        ps2_clk,
    input  wire        ps2_data,

    output wire [15:0] led,
    output wire        vga_hs,
    output wire        vga_vs,
    output wire [3:0]  vga_r,
    output wire [3:0]  vga_g,
    output wire [3:0]  vga_b
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // Phase-aligned 100 MHz / 25 MHz MMCM clock & reset generation
    // -------------------------------------------------------------------------
    wire clk_100, clk_25, mmcm_locked, rst_100_n, rst_25_n;

    clk_gen_vga u_clk (
        .clk_in_100m (clk),
        .rst_n       (rst_n),
        .clk_100     (clk_100),
        .clk_25      (clk_25),
        .locked      (mmcm_locked),
        .rst_100_n   (rst_100_n),
        .rst_25_n    (rst_25_n)
    );

    // -------------------------------------------------------------------------
    // PS/2 Receiver + Key Decoder (100 MHz domain)
    // -------------------------------------------------------------------------
    wire [7:0] ps2_byte;
    wire       ps2_valid, ps2_err;

    ps2_rx u_ps2_rx (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .ps2_clk  (ps2_clk),
        .ps2_data (ps2_data),
        .rx_data  (ps2_byte),
        .rx_valid (ps2_valid),
        .rx_err   (ps2_err)
    );

    wire key_up, key_dn, key_lt, key_rt, key_rot;
    wire key_sel1, key_sel2, key_sel3, key_tab, key_ok, key_mode, key_esc;
    wire any_key_pulse;
    wire [7:0] last_scancode;

    ps2_key_decoder u_ps2_dec (
        .clk           (clk_100),
        .rst_n         (rst_100_n),
        .scancode      (ps2_byte),
        .sc_valid      (ps2_valid),
        .sc_err        (ps2_err),
        .key_up        (key_up),
        .key_dn        (key_dn),
        .key_lt        (key_lt),
        .key_rt        (key_rt),
        .key_rot       (key_rot),
        .key_sel1      (key_sel1),
        .key_sel2      (key_sel2),
        .key_sel3      (key_sel3),
        .key_tab       (key_tab),
        .key_ok        (key_ok),
        .key_mode      (key_mode),
        .key_esc       (key_esc),
        .any_key_pulse (any_key_pulse),
        .last_scancode (last_scancode)
    );

    // -------------------------------------------------------------------------
    // Interactive Dummy Game Scene (100 MHz domain)
    // -------------------------------------------------------------------------
    // Packed 6 ships: {col[3:0], row[2:0], dir[1:0], hit_mask[2:0]}
    localparam [11:0] DUMMY_P1_BB = {4'd1, 3'd1, DIR_E, 3'b000}; // intact len 3
    localparam [11:0] DUMMY_P1_CR = {4'd1, 3'd3, DIR_S, 3'b001}; // damaged len 2
    localparam [11:0] DUMMY_P1_PB = {4'd4, 3'd5, DIR_E, 3'b011}; // sunk len 2

    localparam [11:0] DUMMY_P2_BB = {4'd8,  3'd1, DIR_E, 3'b000}; // intact len 3
    localparam [11:0] DUMMY_P2_CR = {4'd11, 3'd2, DIR_S, 3'b010}; // damaged len 2
    localparam [11:0] DUMMY_P2_PB = {4'd9,  3'd6, DIR_E, 3'b011}; // sunk len 2

    wire [71:0] dummy_ships_flat  = {DUMMY_P2_PB, DUMMY_P2_CR, DUMMY_P2_BB,
                                     DUMMY_P1_PB, DUMMY_P1_CR, DUMMY_P1_BB};
    wire [5:0]  dummy_ships_alive = 6'b011_011; // both PBs sunk, BB & CR alive
    wire [5:0]  dummy_ships_vis   = VIEW_MASTER ? 6'b111_111 : 6'b100_111;

    reg [223:0] shot_marks;
    reg [3:0]   aim_col;
    reg [2:0]   aim_row;
    reg [2:0]   slot0, slot1;
    reg         freeze_p1, freeze_p2;
    reg         sonar_p1_det;
    reg         banner_active;
    reg [1:0]   banner_skill;
    reg [3:0]   key_cnt;
    reg         ps2_err_sticky;

    wire [7:0] aim_tile_idx = ({4'd0, aim_row} * 8'd14) + {4'd0, aim_col};
    wire [1:0] cur_aim_mark = shot_marks[aim_tile_idx * 2 +: 2];

    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            shot_marks     <= 224'd0;
            // Pre-populate sample hit/miss markers
            shot_marks[(3*14 + 1) * 2 +: 2]  <= MARK_HIT;
            shot_marks[(5*14 + 4) * 2 +: 2]  <= MARK_HIT;
            shot_marks[(5*14 + 5) * 2 +: 2]  <= MARK_HIT;
            shot_marks[(2*14 + 5) * 2 +: 2]  <= MARK_MISS;
            shot_marks[(3*14 + 11) * 2 +: 2] <= MARK_HIT;
            shot_marks[(6*14 + 9) * 2 +: 2]  <= MARK_HIT;
            shot_marks[(6*14 + 10) * 2 +: 2] <= MARK_HIT;
            shot_marks[(4*14 + 12) * 2 +: 2] <= MARK_MISS;

            aim_col        <= 4'd10;
            aim_row        <= 3'd3;
            slot0          <= SKILL_SHOVE;
            slot1          <= SKILL_SONAR;
            freeze_p1      <= 1'b0;
            freeze_p2      <= 1'b1;
            sonar_p1_det   <= 1'b1;
            banner_active  <= 1'b1;
            banner_skill   <= LAST_SHOVE;
            key_cnt        <= 4'd0;
            ps2_err_sticky <= 1'b0;
        end else begin
            if (ps2_err)       ps2_err_sticky <= 1'b1;
            if (any_key_pulse) key_cnt <= key_cnt + 4'd1;

            if (key_esc) begin
                aim_col       <= 4'd10;
                aim_row       <= 3'd3;
                slot0         <= SKILL_SHOVE;
                slot1         <= SKILL_SONAR;
                freeze_p1     <= 1'b0;
                freeze_p2     <= 1'b1;
                sonar_p1_det  <= 1'b1;
                banner_active <= 1'b1;
                banner_skill  <= LAST_SHOVE;
            end else begin
                if (key_up && (aim_row > ROW_MIN))        aim_row <= aim_row - 3'd1;
                if (key_dn && (aim_row < ROW_MAX))        aim_row <= aim_row + 3'd1;
                if (key_lt && (aim_col > P2_COL_MIN))     aim_col <= aim_col - 4'd1;
                if (key_rt && (aim_col < P2_COL_MAX))     aim_col <= aim_col + 4'd1;

                if (key_ok) begin
                    shot_marks[aim_tile_idx * 2 +: 2] <=
                        (cur_aim_mark == MARK_NONE) ? MARK_MISS :
                        ((cur_aim_mark == MARK_MISS) ? MARK_HIT : MARK_NONE);
                end
                if (key_sel1) slot0 <= (slot0 == SKILL_SONAR) ? SKILL_EMPTY : (slot0 + 3'd1);
                if (key_sel2) slot1 <= (slot1 == SKILL_SONAR) ? SKILL_EMPTY : (slot1 + 3'd1);
                if (key_sel3) sonar_p1_det <= ~sonar_p1_det;
                if (key_rot) begin
                    freeze_p1 <= ~freeze_p1;
                    freeze_p2 <= ~freeze_p2;
                end
                if (key_mode) begin
                    banner_active <= 1'b1;
                    banner_skill  <= banner_skill + 2'd1;
                end
            end
        end
    end

    assign led[7:0]   = last_scancode;
    assign led[8]     = banner_active;
    assign led[9]     = sonar_p1_det;
    assign led[10]    = mmcm_locked;
    assign led[11]    = ps2_err_sticky;
    assign led[15:12] = key_cnt;

    // -------------------------------------------------------------------------
    // 640x480 @ 60 Hz VGA Timing & Renderer (25 MHz domain)
    // -------------------------------------------------------------------------
    wire [9:0] pix_x, pix_y;
    wire       video_active, frame_tick_unused, hsync_raw, vsync_raw;

    vga_timing u_vga_timing (
        .clk_pix      (clk_25),
        .rst_n        (rst_25_n),
        .pix_x        (pix_x),
        .pix_y        (pix_y),
        .video_active (video_active),
        .frame_tick   (frame_tick_unused),
        .hsync        (hsync_raw),
        .vsync        (vsync_raw)
    );

    vga_renderer #(
        .VIEW_MASTER(VIEW_MASTER),
        .IS_P2      (1'b0)
    ) u_vga_render (
        .clk_pix        (clk_25),
        .rst_n          (rst_25_n),
        .pix_x          (pix_x),
        .pix_y          (pix_y),
        .video_active   (video_active),
        .hsync_in       (hsync_raw),
        .vsync_in       (vsync_raw),
        .ships_flat     (dummy_ships_flat),
        .ships_alive    (dummy_ships_alive),
        .ships_visible  (dummy_ships_vis),
        .shot_marks     (shot_marks),
        .screen         (SCR_BATTLE),
        .turn           (TURN_P1),
        .winner         (WIN_NONE),
        .round_limit_en (1'b1),
        .rounds_left    (4'd12),
        .p1_ready       (1'b1),
        .p2_ready       (1'b1),
        .freeze_p1      (freeze_p1),
        .freeze_p2      (freeze_p2),
        .p1_hp          (3'd4),
        .p2_hp          (3'd4),
        .slot0          (slot0),
        .slot1          (slot1),
        .charge_move_cnt(1'b1),
        .sonar_ttl      (2'd2),
        .sonar_p1_valid (1'b1),
        .sonar_p1_col   (4'd8),
        .sonar_p1_row   (3'd1),
        .sonar_p1_det   (sonar_p1_det),
        .sonar_p2_valid (1'b1),
        .sonar_p2_col   (4'd4),
        .sonar_p2_row   (3'd1),
        .sonar_p2_det   (1'b0),
        .sel_ship       (SHIP_BB),
        .local_ready    (1'b0),
        .aim_col        (aim_col),
        .aim_row        (aim_row),
        .banner_active  (banner_active),
        .banner_skill   (banner_skill),
        .link_ok_p1     (1'b1),
        .link_ok_p2     (1'b1),
        .vga_hs         (vga_hs),
        .vga_vs         (vga_vs),
        .vga_r          (vga_r),
        .vga_g          (vga_g),
        .vga_b          (vga_b)
    );

endmodule
