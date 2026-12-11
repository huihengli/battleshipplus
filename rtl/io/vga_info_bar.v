`timescale 1ns / 1ps

// module: vga_info_bar
// purpose: dedicated ES2E3 100 px tall full-width Info Bar renderer (y = 0..99, x = 0..639)
//          for BattleshipPlus (Group O). Instantiated on all 3 FPGA displays (Master + P1 + P2).
//          features:
//            - Group O unique deep teal-navy palette with role-themed borders
//            - 2x game title ("BATTLESHIP PLUS") and all 3 Group O student IDs
//              (5707231 - 5588504 - 5697826)
//            - 3 live animated multi-color bitmap sprites driven from sprite_rom:
//                * P1 Blue Fleet warship sprite (32x16, facing East, bobbing on swells)
//                * P2 Red Fleet warship sprite  (32x16, mirrored West, bobbing out-of-phase)
//                * Group O 16x16 Naval Anchor crest sprite (center emblem)
//            - Live synchronized P1/P2 fleet HP bars, phase badge, link health, round/mode pill
//            - 60 Hz rotating naval radar scope with pulsing target blip & ocean wave bar

module vga_info_bar #(
    parameter [0:0] VIEW_MASTER = 1'b1,
    parameter [0:0] IS_P2       = 1'b0
)(
    input  wire [9:0]  pix_x,
    input  wire [9:0]  pix_y,
    input  wire [7:0]  anim_frame,

    input  wire [1:0]  r_screen,
    input  wire [1:0]  r_turn,
    input  wire [1:0]  r_winner,
    input  wire        r_round_lim_en,
    input  wire [3:0]  r_rounds_left,
    input  wire        r_p1_ready,
    input  wire        r_p2_ready,
    input  wire        r_freeze_p1,
    input  wire        r_freeze_p2,
    input  wire [2:0]  r_p1_hp,
    input  wire [2:0]  r_p2_hp,
    input  wire        r_link_ok_p1,
    input  wire        r_link_ok_p2,
    input  wire        r_easter_egg,

    // Info Bar background + sprite pixel output (valid when pix_y < 100)
    output reg  [11:0] info_rgb,

    // Text request outputs fed to shared font_5x7 ROM in vga_renderer
    output reg         txt_en,
    output reg  [6:0]  txt_char,
    output reg  [2:0]  txt_row,
    output reg  [2:0]  txt_col,
    output reg  [11:0] txt_color
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // Group O Info Bar Palette
    // -------------------------------------------------------------------------
    localparam [11:0] COL_BG_INFO    = 12'h013; // Group O unique deep teal-navy Info Bar
    localparam [11:0] COL_PANEL_IN   = 12'h124;
    localparam [11:0] COL_BORDER_UI  = 12'h369;
    localparam [11:0] COL_BORDER_DIM = 12'h235;

    localparam [11:0] COL_THEME_M    = 12'h95F; // Master purple accent
    localparam [11:0] COL_THEME_P1   = 12'h3AF; // P1 blue/cyan accent
    localparam [11:0] COL_THEME_P2   = 12'hF45; // P2 red/coral accent
    localparam [11:0] COL_THEME      = VIEW_MASTER ? COL_THEME_M :
                                       (IS_P2 ? COL_THEME_P2 : COL_THEME_P1);

    localparam [11:0] COL_P1_HULL    = 12'h27D;
    localparam [11:0] COL_P1_HI      = 12'h6CF;
    localparam [11:0] COL_P2_HULL    = 12'hC23;
    localparam [11:0] COL_P2_HI      = 12'hF77;
    localparam [11:0] COL_SHIP_SUNK  = 12'h811;
    localparam [11:0] COL_SHIP_DARK  = 12'h400;

    localparam [11:0] COL_RETICLE    = 12'hFF0;
    localparam [11:0] COL_FREEZE     = 12'h4DF;
    localparam [11:0] COL_RADAR_BG   = 12'h021;
    localparam [11:0] COL_RADAR_RING = 12'h153;
    localparam [11:0] COL_RADAR_BEAM = 12'h4F6;

    localparam [11:0] COL_WHITE      = 12'hFFF;
    localparam [11:0] COL_GRAY       = 12'h89A;
    localparam [11:0] COL_GREEN      = 12'h3E5;
    localparam [11:0] COL_RED        = 12'hF44;
    localparam [11:0] COL_AMBER      = 12'hFB3;
    localparam [11:0] COL_CYAN       = 12'h5DF;

    wire my_turn_now = (IS_P2 && (r_turn == TURN_P2)) || (!IS_P2 && (r_turn == TURN_P1));

    // -------------------------------------------------------------------------
    // 1. Multi-Color Pixel-Art Bitmap Sprites (via sprite_rom)
    //    - P1 Warship Sprite : x = 136..167, y = 60..75 (bobbing +/-1 px)
    //    - P2 Warship Sprite : x = 292..323, y = 60..75 (mirrored, out-of-phase)
    //    - Naval Anchor Crest: x = 362..377, y = 26..41 (16x16 Group O emblem)
    // -------------------------------------------------------------------------
    wire [9:0] p1_spr_y0 = (r_p1_hp != 3'd0 && anim_frame[4])  ? 10'd59 : 10'd60;
    wire [9:0] p2_spr_y0 = (r_p2_hp != 3'd0 && !anim_frame[4]) ? 10'd59 : 10'd60;

    wire in_spr_p1     = (pix_x >= 10'd136) && (pix_x < 10'd168) &&
                         (pix_y >= p1_spr_y0) && (pix_y < (p1_spr_y0 + 10'd16));
    wire in_spr_p2     = (pix_x >= 10'd292) && (pix_x < 10'd324) &&
                         (pix_y >= p2_spr_y0) && (pix_y < (p2_spr_y0 + 10'd16));
    wire in_spr_anchor = (pix_x >= 10'd362) && (pix_x < 10'd378) &&
                         (pix_y >= 10'd26)  && (pix_y < 10'd42);

    wire [9:0] p1_spr_dx  = pix_x - 10'd136;
    wire [9:0] p1_spr_dy  = pix_y - p1_spr_y0;
    wire [9:0] p2_spr_dx  = pix_x - 10'd292;
    wire [9:0] p2_spr_dy  = pix_y - p2_spr_y0;
    wire [9:0] anc_spr_dx = pix_x - 10'd362;
    wire [9:0] anc_spr_dy = pix_y - 10'd26;

    // Shared sprite_rom address mux (regions are spatially disjoint -> 1 ROM instance)
    wire       spr_id  = in_spr_anchor ? 1'b1 : 1'b0;
    wire [3:0] spr_row = in_spr_anchor ? anc_spr_dy[3:0] :
                         (in_spr_p1    ? {1'b0, p1_spr_dy[3:1]} : {1'b0, p2_spr_dy[3:1]});
    wire [3:0] spr_col = in_spr_anchor ? anc_spr_dx[3:0] :
                         (in_spr_p1    ? p1_spr_dx[4:1] : (4'd15 - p2_spr_dx[4:1])); // P2 mirrored West

    wire [1:0] spr_px_idx;
    sprite_rom u_sprite_rom (
        .spr_id (spr_id),
        .row    (spr_row),
        .col    (spr_col),
        .px_idx (spr_px_idx)
    );

    wire spr_active = (in_spr_p1 || in_spr_p2 || in_spr_anchor) && (spr_px_idx != 2'd0);

    reg [11:0] spr_rgb;
    always @(*) begin
        spr_rgb = COL_WHITE;
        if (in_spr_p1) begin
            case (spr_px_idx)
                2'd1: spr_rgb = (r_p1_hp == 3'd0) ? COL_SHIP_SUNK : COL_P1_HULL;
                2'd2: spr_rgb = (r_p1_hp == 3'd0) ? COL_SHIP_DARK : COL_P1_HI;
                2'd3: spr_rgb = (r_p1_hp == 3'd0) ? COL_RED       : (anim_frame[4] ? COL_AMBER : COL_WHITE);
                default: spr_rgb = COL_BG_INFO;
            endcase
        end else if (in_spr_p2) begin
            case (spr_px_idx)
                2'd1: spr_rgb = (r_p2_hp == 3'd0) ? COL_SHIP_SUNK : COL_P2_HULL;
                2'd2: spr_rgb = (r_p2_hp == 3'd0) ? COL_SHIP_DARK : COL_P2_HI;
                2'd3: spr_rgb = (r_p2_hp == 3'd0) ? COL_RED       : (anim_frame[4] ? COL_WHITE : COL_AMBER);
                default: spr_rgb = COL_BG_INFO;
            endcase
        end else begin
            // Group O 16x16 Naval Anchor crest
            case (spr_px_idx)
                2'd2: spr_rgb = r_easter_egg ? COL_WHITE : COL_CYAN;
                2'd3: spr_rgb = (r_easter_egg && anim_frame[4]) ? COL_RETICLE : COL_AMBER;
                default: spr_rgb = COL_THEME;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 2. Animated 60 Hz Radar Scope (x = 554..626, y = 14..86) & Wave Bar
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

    wire on_radar_blip = in_radar_disc && !anim_frame[4] &&
                         (rad_dx >= 8'sd12) && (rad_dx <= 8'sd16) &&
                         (rad_dy >= -8'sd14) && (rad_dy <= -8'sd10);

    // Animated wave pulse bar along bottom of Info Bar (y = 89..93, x = 16..539)
    wire in_info_wave    = (pix_y >= 10'd89) && (pix_y <= 10'd93) &&
                           (pix_x >= 10'd16) && (pix_x < 10'd540);
    wire [5:0] wave_phase = pix_x[6:1] + anim_frame[5:0];
    wire on_info_wave_hi  = in_info_wave && (wave_phase[4:2] == 3'b000);

    // -------------------------------------------------------------------------
    // 3. Info Bar Boxes & Bobbing Fleet HP Bars
    // -------------------------------------------------------------------------
    wire in_phase_box = (pix_x >= 10'd280) && (pix_x < 10'd408) && (pix_y >= 10'd6) && (pix_y < 10'd24);
    wire bd_phase_box = in_phase_box && ((pix_x == 10'd280) || (pix_x == 10'd407) || (pix_y == 10'd6) || (pix_y == 10'd23));

    // P1 Fleet HP Bar: 7 bobbing blue pips at x = 16..127 (stride 16), y = 63..75
    wire [9:0] p1_hp_dx   = pix_x - 10'd16;
    wire [2:0] p1_pip_idx = p1_hp_dx[6:4]; // 0..6
    wire       p1_pip_lit = ({1'b0, p1_pip_idx} < {1'b0, r_p1_hp});
    wire [9:0] p1_pip_y0  = (p1_pip_lit && (p1_pip_idx[0] ^ anim_frame[4])) ? 10'd63 : 10'd64;
    wire in_p1_hp_bar     = (pix_x >= 10'd16) && (pix_x < 10'd128) && (pix_x[3:0] < 4'd12) &&
                            (pix_y >= p1_pip_y0) && (pix_y < (p1_pip_y0 + 10'd12));
    wire p1_pip_hi        = in_p1_hp_bar && p1_pip_lit && (pix_y == p1_pip_y0);

    // P2 Fleet HP Bar: 7 bobbing red pips at x = 176..287 (stride 16), y = 63..75
    wire [9:0] p2_hp_dx   = pix_x - 10'd176;
    wire [2:0] p2_pip_idx = p2_hp_dx[6:4]; // 0..6
    wire       p2_pip_lit = ({1'b0, p2_pip_idx} < {1'b0, r_p2_hp});
    wire [9:0] p2_pip_y0  = (p2_pip_lit && (p2_pip_idx[0] ^ anim_frame[4])) ? 10'd63 : 10'd64;
    wire in_p2_hp_bar     = (pix_x >= 10'd176) && (pix_x < 10'd288) && (pix_x[3:0] < 4'd12) &&
                            (pix_y >= p2_pip_y0) && (pix_y < (p2_pip_y0 + 10'd12));
    wire p2_pip_hi        = in_p2_hp_bar && p2_pip_lit && (pix_y == p2_pip_y0);

    // Info-Bar Live Status Pill (x = 328..539, y = 60..80)
    wire in_rnd_box = (pix_x >= 10'd328) && (pix_x < 10'd540) && (pix_y >= 10'd60) && (pix_y < 10'd80);
    wire bd_rnd_box = in_rnd_box && ((pix_x == 10'd328) || (pix_x == 10'd539) || (pix_y == 10'd60) || (pix_y == 10'd79));

    // -------------------------------------------------------------------------
    // 4. Info Bar Pixel Color Compositor (Background + Sprites + Radar + Pips)
    // -------------------------------------------------------------------------
    always @(*) begin
        info_rgb = COL_BG_INFO;
        if ((pix_y <= 10'd1) || (pix_y >= 10'd98)) begin
            info_rgb = COL_THEME;
        end else if (spr_active) begin
            info_rgb = spr_rgb;
        end else if (on_radar_rim) begin
            info_rgb = COL_THEME;
        end else if (on_radar_blip) begin
            info_rgb = COL_AMBER;
        end else if (on_radar_beam) begin
            info_rgb = COL_RADAR_BEAM;
        end else if (on_radar_ring) begin
            info_rgb = COL_RADAR_RING;
        end else if (in_radar_disc) begin
            info_rgb = COL_RADAR_BG;
        end else if (in_info_wave) begin
            info_rgb = on_info_wave_hi ? COL_THEME : COL_BORDER_DIM;
        end else if (bd_phase_box) begin
            info_rgb = (r_screen == SCR_BATTLE && !VIEW_MASTER && my_turn_now && anim_frame[4]) ? COL_RETICLE : COL_THEME;
        end else if (in_phase_box) begin
            info_rgb = COL_PANEL_IN;
        end else if (bd_rnd_box) begin
            info_rgb = r_easter_egg ? COL_AMBER : COL_BORDER_UI;
        end else if (in_rnd_box) begin
            info_rgb = COL_PANEL_IN;
        end else if (p1_pip_hi) begin
            info_rgb = COL_P1_HI;
        end else if (in_p1_hp_bar) begin
            info_rgb = p1_pip_lit ? COL_THEME_P1 : 12'h123;
        end else if (p2_pip_hi) begin
            info_rgb = COL_P2_HI;
        end else if (in_p2_hp_bar) begin
            info_rgb = p2_pip_lit ? COL_THEME_P2 : 12'h311;
        end
    end

    // -------------------------------------------------------------------------
    // 5. Zone A: Info Bar Text Mapper (Title, Student IDs, HP Labels, Status)
    // -------------------------------------------------------------------------
    function [6:0] dig_char;
        input [3:0] d;
        begin
            dig_char = 7'd48 + {3'd0, d};
        end
    endfunction

    wire [5:0] c16      = pix_x[9:4]; // 0..39 (16 px pitch)
    wire [6:0] c8       = pix_x[9:3]; // 0..79 ( 8 px pitch)
    wire [3:0] rnd_tens = (r_rounds_left >= 4'd10) ? 4'd1 : 4'd0;
    wire [3:0] rnd_ones = (r_rounds_left >= 4'd10) ? (r_rounds_left - 4'd10) : r_rounds_left;

    always @(*) begin
        txt_char  = 7'd32;
        txt_row   = 3'd0;
        txt_col   = 3'd7;
        txt_en    = 1'b0;
        txt_color = COL_WHITE;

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
                end else if (c8 >= 7'd53) begin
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

                if (c8 <= 7'd41) begin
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
    end

endmodule
