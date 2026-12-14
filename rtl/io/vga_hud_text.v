`timescale 1ns / 1ps
`default_nettype none

// module:  vga_hud_text
// author:  Huiheng (5697826), Antoine (5588504)
// purpose: combinational text character and colour mapper for vga zones outside the info bar;
//          delegates menu/victory overlays to vga_overlay_text and draws grid labels, ship tags, and bottom hud bars

module vga_hud_text #(
    parameter [0:0] VIEW_MASTER = 1'b1,
    parameter [0:0] IS_P2 = 1'b0
)(
    input wire [9:0] pix_x,
    input wire [9:0] pix_y,
    input wire [7:0] anim_frame,

    // decoded grid coordinates and ship-tag helpers
    input wire [3:0] tile_col,
    input wire [2:0] tile_row,
    input wire [4:0] loc_x,
    input wire [4:0] loc_y,
    input wire in_ship_tag_box,
    input wire [1:0] tile_ship_idx,
    input wire tile_ship_alive,

    // active overlay and panel flags
    input wire aim_ui_en,
    input wire show_menu,
    input wire in_menu_card,
    input wire show_vic,
    input wire in_vic_card,
    input wire show_s_place_bar,
    input wire slots_full,
    input wire my_turn_now,

    // vblank-snapshotted game state
    input wire [1:0] r_screen,
    input wire [1:0] r_winner,
    input wire r_round_lim_en,
    input wire [2:0] r_p1_hp,
    input wire [2:0] r_p2_hp,
    input wire [2:0] r_slot0,
    input wire [2:0] r_slot1,
    input wire r_charge_cnt,
    input wire [1:0] r_sel_ship,
    input wire r_local_ready,
    input wire [3:0] r_aim_col,
    input wire [2:0] r_aim_row,
    input wire r_banner_active,
    input wire [1:0] r_banner_skill,
    input wire r_link_ok_p1,
    input wire r_link_ok_p2,
    input wire r_easter_egg,
    input wire r_place_err_flash,

    output reg txt_en,
    output reg [6:0] txt_char,
    output reg [2:0] txt_row,
    output reg [2:0] txt_col,
    output reg [11:0] txt_color
);

    `include "game_defs.vh"

    localparam [9:0] GRID_X0 = 10'd96;
    localparam [9:0] GRID_X1 = 10'd544;
    localparam [9:0] GRID_Y0 = 10'd116;
    localparam [9:0] GRID_Y1 = 10'd372;

    localparam [11:0] COL_THEME_M = 12'h95F;
    localparam [11:0] COL_THEME_P1 = 12'h3AF;
    localparam [11:0] COL_THEME_P2 = 12'hF45;
    localparam [11:0] COL_THEME = VIEW_MASTER ? COL_THEME_M : (IS_P2 ? COL_THEME_P2 : COL_THEME_P1);

    localparam [11:0] COL_RETICLE = 12'hFF0;
    localparam [11:0] COL_SONAR_DET = 12'h4F4;
    localparam [11:0] COL_FREEZE = 12'h4DF;
    localparam [11:0] COL_WHITE = 12'hFFF;
    localparam [11:0] COL_GRAY = 12'h89A;
    localparam [11:0] COL_DIM_GRAY = 12'h567;
    localparam [11:0] COL_GREEN = 12'h3E5;
    localparam [11:0] COL_RED = 12'hF44;
    localparam [11:0] COL_AMBER = 12'hFB3;
    localparam [11:0] COL_CYAN = 12'h5DF;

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
                SKILL_SHOVE: skill_color = COL_AMBER;
                SKILL_FREEZE: skill_color = COL_FREEZE;
                SKILL_RECOVERY: skill_color = COL_GREEN;
                SKILL_SONAR: skill_color = COL_SONAR_DET;
                default: skill_color = COL_DIM_GRAY;
            endcase
        end
    endfunction

    // delegated menu & victory overlay text sub-module
    wire ov_txt_en;
    wire [6:0] ov_txt_char;
    wire [2:0] ov_txt_row;
    wire [2:0] ov_txt_col;
    wire [11:0] ov_txt_color;

    vga_overlay_text #(
        .VIEW_MASTER(VIEW_MASTER),
        .IS_P2(IS_P2)
    ) u_overlay_text (
        .pix_x(pix_x),
        .pix_y(pix_y),
        .anim_frame(anim_frame),
        .show_menu(show_menu),
        .in_menu_card(in_menu_card),
        .show_vic(show_vic),
        .in_vic_card(in_vic_card),
        .r_winner(r_winner),
        .r_round_lim_en(r_round_lim_en),
        .r_p1_hp(r_p1_hp),
        .r_p2_hp(r_p2_hp),
        .r_link_ok_p1(r_link_ok_p1),
        .r_link_ok_p2(r_link_ok_p2),
        .r_easter_egg(r_easter_egg),
        .txt_en(ov_txt_en),
        .txt_char(ov_txt_char),
        .txt_row(ov_txt_row),
        .txt_col(ov_txt_col),
        .txt_color(ov_txt_color)
    );

    wire [5:0] c16 = pix_x[9:4]; // 0..39 (16 px pitch)
    wire [6:0] c8 = pix_x[9:3]; // 0..79 (8 px pitch)

    // explicit offsets to avoid implicit width truncation
    wire [9:0] dy_col_hdr = pix_y - 10'd105;
    wire [4:0] dx_col_hdr = loc_x - 5'd13;
    wire [4:0] dy_row_hdr = loc_y - 5'd12;
    wire [9:0] dx_row_l = pix_x - 10'd76;
    wire [9:0] dx_row_r = pix_x - 10'd558;
    wire [4:0] dx_tag_0 = loc_x - 5'd10;
    wire [4:0] dx_tag_1 = loc_x - 5'd17;
    wire [9:0] dy_m_hdr = pix_y - 10'd390;
    wire [9:0] dy_m_card = pix_y - 10'd412;
    wire [9:0] dy_foot = pix_y - 10'd461;
    wire [9:0] dy_sp_btn = pix_y - 10'd399;
    wire [9:0] dy_sp_sub = pix_y - 10'd431;
    wire [9:0] dy_s_ban = pix_y - 10'd404;
    wire [5:0] s0_pos = c16 - 6'd3;
    wire [5:0] s1_pos = c16 - 6'd16;

    always @(*) begin
        txt_char = 7'd32;
        txt_row = 3'd0;
        txt_col = 3'd7;
        txt_en = 1'b0;
        txt_color = COL_WHITE;

        // zone c: column labels a..n (y = 105..111) with active aim highlight
        if ((pix_y >= 10'd105) && (pix_y < 10'd112) && (pix_x >= GRID_X0) && (pix_x < GRID_X1)) begin
            if ((loc_x >= 5'd13) && (loc_x <= 5'd17)) begin
                txt_en = 1'b1;
                txt_row = dy_col_hdr[2:0];
                txt_col = dx_col_hdr[2:0];
                txt_char = 7'd65 + {3'd0, tile_col}; // 'A'..'N'
                txt_color = (aim_ui_en && (tile_col == r_aim_col)) ? (VIEW_MASTER ? COL_THEME_M : COL_RETICLE) :
                            ((tile_col < 4'd7) ? COL_THEME_P1 : COL_THEME_P2);
            end
        end

        // zone d: row labels 1..8 (left x=76..80 and right x=558..562)
        else if ((pix_y >= GRID_Y0) && (pix_y < GRID_Y1) && (loc_y >= 5'd12) && (loc_y <= 5'd18) &&
                 (((pix_x >= 10'd76) && (pix_x <= 10'd80)) || ((pix_x >= 10'd558) && (pix_x <= 10'd562)))) begin
            txt_en = 1'b1;
            txt_row = dy_row_hdr[2:0];
            txt_char = 7'd49 + {4'd0, tile_row}; // '1'..'8'
            if (pix_x <= 10'd80) begin
                txt_col = dx_row_l[2:0];
                txt_color = (aim_ui_en && (tile_row == r_aim_row)) ? (VIEW_MASTER ? COL_THEME_M : COL_RETICLE) : COL_THEME_P1;
            end else begin
                txt_col = dx_row_r[2:0];
                txt_color = (aim_ui_en && (tile_row == r_aim_row)) ? (VIEW_MASTER ? COL_THEME_M : COL_RETICLE) : COL_THEME_P2;
            end
        end

        // zone v & zone m: delegated to vga_overlay_text
        else if ((show_vic && in_vic_card) || (show_menu && in_menu_card)) begin
            txt_en = ov_txt_en;
            txt_char = ov_txt_char;
            txt_row = ov_txt_row;
            txt_col = ov_txt_col;
            txt_color = ov_txt_color;
        end

        // zone s: on-ship class labels (bb / cr / pb) on grid
        else if (in_ship_tag_box && (loc_y >= 5'd12) && (loc_y <= 5'd18)) begin
            if ((loc_x >= 5'd10) && (loc_x <= 5'd14)) begin
                txt_en = 1'b1;
                txt_row = dy_row_hdr[2:0];
                txt_col = dx_tag_0[2:0];
                txt_char = (tile_ship_idx == SHIP_BB) ? "B" : ((tile_ship_idx == SHIP_CR) ? "C" : "P");
                txt_color = tile_ship_alive ? COL_AMBER : COL_GRAY;
            end else if ((loc_x >= 5'd17) && (loc_x <= 5'd21)) begin
                txt_en = 1'b1;
                txt_row = dy_row_hdr[2:0];
                txt_col = dx_tag_1[2:0];
                txt_char = (tile_ship_idx == SHIP_CR) ? "R" : "B";
                txt_color = tile_ship_alive ? COL_AMBER : COL_GRAY;
            end
        end

        // zone e: bottom bar (y = 372..479)
        else if (VIEW_MASTER) begin
            // master slot 1 / slot 2 / charge headers (1x, y = 390..396)
            if ((pix_y >= 10'd390) && (pix_y < 10'd397) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = dy_m_hdr[2:0];
                txt_col = pix_x[2:0] - 3'd1;
                txt_color = COL_GRAY;
                if ((c8 >= 7'd5) && (c8 <= 7'd19)) begin
                    txt_color = (r_slot0 != SKILL_EMPTY) ? COL_CYAN : COL_GRAY;
                    case (c8)
                        7'd5:  txt_char = "["; 7'd6:  txt_char = "B"; 7'd7:  txt_char = "T";
                        7'd8:  txt_char = "N"; 7'd9:  txt_char = "U"; 7'd10: txt_char = "/";
                        7'd11: txt_char = "1"; 7'd12: txt_char = "]";
                        7'd14: txt_char = "S"; 7'd15: txt_char = "L"; 7'd16: txt_char = "O";
                        7'd17: txt_char = "T"; 7'd19: txt_char = "1";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd31) && (c8 <= 7'd45)) begin
                    txt_color = (r_slot1 != SKILL_EMPTY) ? COL_CYAN : COL_GRAY;
                    case (c8)
                        7'd31: txt_char = "["; 7'd32: txt_char = "B"; 7'd33: txt_char = "T";
                        7'd34: txt_char = "N"; 7'd35: txt_char = "D"; 7'd36: txt_char = "/";
                        7'd37: txt_char = "2"; 7'd38: txt_char = "]";
                        7'd40: txt_char = "S"; 7'd41: txt_char = "L"; 7'd42: txt_char = "O";
                        7'd43: txt_char = "T"; 7'd45: txt_char = "2";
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
            // master skill card names (2x scale, y = 412..425)
            else if ((pix_y >= 10'd412) && (pix_y < 10'd426) && (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = dy_m_card[3:1];
                txt_col = pix_x[3:1] - 3'd1;
                if ((c16 >= 6'd3) && (c16 <= 6'd10)) begin
                    txt_char = skill_char(r_slot0, s0_pos[2:0]);
                    txt_color = skill_color(r_slot0);
                end else if ((c16 >= 6'd16) && (c16 <= 6'd23)) begin
                    txt_char = skill_char(r_slot1, s1_pos[2:0]);
                    txt_color = skill_color(r_slot1);
                end
            end
            // master footer pill (target coords in battle / 3P MASTER) + keybind legend (1x, y = 461..467)
            else if ((pix_y >= 10'd461) && (pix_y < 10'd468) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = dy_foot[2:0];
                txt_col = pix_x[2:0] - 3'd1;
                if ((c8 >= 7'd7) && (c8 <= 7'd19)) begin
                    txt_color = COL_THEME_M;
                    if (r_screen == SCR_BATTLE) begin
                        case (c8)
                            7'd8:  txt_char = "T"; 7'd9:  txt_char = "G"; 7'd10: txt_char = "T"; 7'd11: txt_char = ":";
                            7'd13: txt_char = 7'd65 + {3'd0, r_aim_col};
                            7'd14: txt_char = "-";
                            7'd15: txt_char = "0";
                            7'd16: txt_char = 7'd49 + {4'd0, r_aim_row};
                            default: txt_char = " ";
                        endcase
                    end else begin
                        case (c8)
                            7'd8:  txt_char = "3"; 7'd9:  txt_char = "P"; 7'd11: txt_char = "M";
                            7'd12: txt_char = "A"; 7'd13: txt_char = "S"; 7'd14: txt_char = "T";
                            7'd15: txt_char = "E"; 7'd16: txt_char = "R"; default: txt_char = " ";
                        endcase
                    end
                end else begin
                    txt_color = COL_GRAY;
                    // "WASD:AIM  BTNU/1:S1  BTND/2:S2  SW4:BOT"
                    case (c8)
                        7'd23: txt_char = "W"; 7'd24: txt_char = "A"; 7'd25: txt_char = "S"; 7'd26: txt_char = "D";
                        7'd27: txt_char = ":"; 7'd28: txt_char = "A"; 7'd29: txt_char = "I"; 7'd30: txt_char = "M";
                        7'd33: txt_char = "B"; 7'd34: txt_char = "T"; 7'd35: txt_char = "N"; 7'd36: txt_char = "U";
                        7'd37: txt_char = "/"; 7'd38: txt_char = "1"; 7'd39: txt_char = ":"; 7'd40: txt_char = "S";
                        7'd41: txt_char = "1";
                        7'd44: txt_char = "B"; 7'd45: txt_char = "T"; 7'd46: txt_char = "N"; 7'd47: txt_char = "D";
                        7'd48: txt_char = "/"; 7'd49: txt_char = "2"; 7'd50: txt_char = ":"; 7'd51: txt_char = "S";
                        7'd52: txt_char = "2";
                        7'd55: txt_char = "S"; 7'd56: txt_char = "W"; 7'd57: txt_char = "4"; 7'd58: txt_char = ":";
                        7'd59: txt_char = "B"; 7'd60: txt_char = "O"; 7'd61: txt_char = "T";
                        default: txt_char = " ";
                    endcase
                end
            end
        end else begin
            // slave placement action button labels (1x scale, y = 399..405)
            if (show_s_place_bar && (pix_y >= 10'd399) && (pix_y < 10'd406) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = dy_sp_btn[2:0];
                txt_col = pix_x[2:0] - 3'd1;
                if ((c8 >= 7'd8) && (c8 <= 7'd25)) begin
                    txt_color = COL_WHITE;
                    case (c8)
                        7'd10: txt_char = "["; 7'd11: txt_char = "S"; 7'd12: txt_char = "W"; 7'd13: txt_char = "5";
                        7'd14: txt_char = "]"; 7'd16: txt_char = "S"; 7'd17: txt_char = "H"; 7'd18: txt_char = "I";
                        7'd19: txt_char = "P"; 7'd20: txt_char = ":";
                        7'd21: txt_char = (r_sel_ship == SHIP_BB) ? "B" : ((r_sel_ship == SHIP_CR) ? "C" : "P");
                        7'd22: txt_char = (r_sel_ship == SHIP_CR) ? "R" : "B";
                        default: txt_char = " ";
                    endcase
                end else if ((c8 >= 7'd32) && (c8 <= 7'd48)) begin
                    txt_color = COL_CYAN;
                    case (c8)
                        7'd33: txt_char = "["; 7'd34: txt_char = "S"; 7'd35: txt_char = "W";
                        7'd36: txt_char = "4"; 7'd37: txt_char = "/"; 7'd38: txt_char = "R";
                        7'd39: txt_char = "]"; 7'd41: txt_char = "R"; 7'd42: txt_char = "O";
                        7'd43: txt_char = "T"; 7'd44: txt_char = "A"; 7'd45: txt_char = "T";
                        7'd46: txt_char = "E"; default: txt_char = " ";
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
                            7'd55: txt_char = "["; 7'd56: txt_char = "B"; 7'd57: txt_char = "T"; 7'd58: txt_char = "N";
                            7'd59: txt_char = "C"; 7'd60: txt_char = "/"; 7'd61: txt_char = "S"; 7'd62: txt_char = "P";
                            7'd63: txt_char = "C"; 7'd64: txt_char = "]";
                            7'd66: txt_char = "R"; 7'd67: txt_char = "E"; 7'd68: txt_char = "A"; 7'd69: txt_char = "D";
                            7'd70: txt_char = "Y"; default: txt_char = " ";
                        endcase
                    end
                end
            end
            // slave placement sub-status line (1x, y = 431..437)
            else if (show_s_place_bar && (pix_y >= 10'd431) && (pix_y < 10'd438) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = dy_sp_sub[2:0];
                txt_col = pix_x[2:0] - 3'd1;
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
                        7'd16: txt_char = "B"; 7'd17: txt_char = "T"; 7'd18: txt_char = "N"; 7'd19: txt_char = "S";
                        7'd20: txt_char = ":"; 7'd21: txt_char = "M"; 7'd22: txt_char = "O"; 7'd23: txt_char = "V";
                        7'd24: txt_char = "E";
                        7'd27: txt_char = "S"; 7'd28: txt_char = "W"; 7'd29: txt_char = "5"; 7'd30: txt_char = ":";
                        7'd31: txt_char = "N"; 7'd32: txt_char = "E"; 7'd33: txt_char = "X"; 7'd34: txt_char = "T";
                        7'd36: txt_char = "S"; 7'd37: txt_char = "H"; 7'd38: txt_char = "I"; 7'd39: txt_char = "P";
                        7'd42: txt_char = "S"; 7'd43: txt_char = "W"; 7'd44: txt_char = "4"; 7'd45: txt_char = ":";
                        7'd46: txt_char = "R"; 7'd47: txt_char = "O"; 7'd48: txt_char = "T"; 7'd49: txt_char = "A";
                        7'd50: txt_char = "T"; 7'd51: txt_char = "E";
                        7'd54: txt_char = "B"; 7'd55: txt_char = "T"; 7'd56: txt_char = "N"; 7'd57: txt_char = "C";
                        7'd58: txt_char = ":"; 7'd59: txt_char = "R"; 7'd60: txt_char = "E"; 7'd61: txt_char = "A";
                        7'd62: txt_char = "D"; 7'd63: txt_char = "Y";
                        default: txt_char = " ";
                    endcase
                end
            end
            // slave general event banner / turn status (2x scale, y = 404..417)
            else if (!show_s_place_bar && (pix_y >= 10'd404) && (pix_y < 10'd418) &&
                     (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = dy_s_ban[3:1];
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
                    if (r_winner == WIN_P3) begin
                        txt_color = COL_THEME_M;
                        case (c16)
                            6'd11: txt_char = "V"; 6'd12: txt_char = "I"; 6'd13: txt_char = "C"; 6'd14: txt_char = "T";
                            6'd15: txt_char = "O"; 6'd16: txt_char = "R"; 6'd17: txt_char = "Y"; 6'd19: txt_char = "-";
                            6'd21: txt_char = "P"; 6'd22: txt_char = "3";
                            6'd24: txt_char = "W"; 6'd25: txt_char = "I"; 6'd26: txt_char = "N"; 6'd27: txt_char = "S";
                            6'd28: txt_char = "!"; default: txt_char = " ";
                        endcase
                    end else begin
                        txt_color = COL_AMBER;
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
            // slave footer pill (aim coords / board id) + keybind legend (1x, y = 461..467)
            else if ((pix_y >= 10'd461) && (pix_y < 10'd468) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = dy_foot[2:0];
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
                        7'd23: txt_char = "B"; 7'd24: txt_char = "T"; 7'd25: txt_char = "N"; 7'd26: txt_char = "/";
                        7'd27: txt_char = "W"; 7'd28: txt_char = "A"; 7'd29: txt_char = "S"; 7'd30: txt_char = "D";
                        7'd31: txt_char = ":"; 7'd32: txt_char = "M"; 7'd33: txt_char = "O"; 7'd34: txt_char = "V";
                        7'd35: txt_char = "E";
                        7'd38: txt_char = "S"; 7'd39: txt_char = "W"; 7'd40: txt_char = "5"; 7'd41: txt_char = ":";
                        7'd42: txt_char = "S"; 7'd43: txt_char = "H"; 7'd44: txt_char = "I"; 7'd45: txt_char = "P";
                        7'd48: txt_char = "S"; 7'd49: txt_char = "W"; 7'd50: txt_char = "4"; 7'd51: txt_char = "/";
                        7'd52: txt_char = "R"; 7'd53: txt_char = ":"; 7'd54: txt_char = "R"; 7'd55: txt_char = "O";
                        7'd56: txt_char = "T";
                        7'd59: txt_char = "B"; 7'd60: txt_char = "T"; 7'd61: txt_char = "N"; 7'd62: txt_char = "C";
                        7'd63: txt_char = ":"; 7'd64: txt_char = "F"; 7'd65: txt_char = "I"; 7'd66: txt_char = "R";
                        7'd67: txt_char = "E";
                        default: txt_char = " ";
                    endcase
                end
            end
        end
    end

endmodule

`default_nettype wire
