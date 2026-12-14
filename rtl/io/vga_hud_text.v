`timescale 1ns / 1ps
`default_nettype none

// module:  vga_hud_text
// author:  Huiheng (5697826), Antoine (5588504)
// purpose: combinational text character and colour mapper for vga zones outside the info bar;
//          covers grid labels, menu/victory overlays, ship tags, skill prompts, and bottom hud bars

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
                SKILL_SHOVE: skill_color = COL_AMBER;
                SKILL_FREEZE: skill_color = COL_FREEZE;
                SKILL_RECOVERY: skill_color = COL_GREEN;
                SKILL_SONAR: skill_color = COL_SONAR_DET;
                default: skill_color = COL_DIM_GRAY;
            endcase
        end
    endfunction

    wire [5:0] c16 = pix_x[9:4]; // 0..39 (16 px pitch)
    wire [6:0] c8 = pix_x[9:3]; // 0..79 (8 px pitch)
    wire [9:0] mt_dx = pix_x - 10'd200;
    wire [3:0] mt_ch = mt_dx[7:4];
    wire [9:0] m8_dx = pix_x - 10'd144;
    wire [5:0] m8_c = m8_dx[8:3];
    wire both_links_ok = r_link_ok_p1 && r_link_ok_p2;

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
                txt_row = pix_y - 10'd105;
                txt_col = loc_x - 5'd13;
                txt_char = 7'd65 + {3'd0, tile_col}; // 'A'..'N'
                txt_color = (aim_ui_en && (tile_col == r_aim_col)) ? COL_RETICLE :
                            ((tile_col < 4'd7) ? COL_THEME_P1 : COL_THEME_P2);
            end
        end

        // zone d: row labels 1..8 (left x=76..80 and right x=558..562)
        else if ((pix_y >= GRID_Y0) && (pix_y < GRID_Y1) && (loc_y >= 5'd12) && (loc_y <= 5'd18) &&
                 (((pix_x >= 10'd76) && (pix_x <= 10'd80)) || ((pix_x >= 10'd558) && (pix_x <= 10'd562)))) begin
            txt_en = 1'b1;
            txt_row = loc_y - 5'd12;
            txt_char = 7'd49 + {4'd0, tile_row}; // '1'..'8'
            if (pix_x <= 10'd80) begin
                txt_col = pix_x - 10'd76;
                txt_color = (aim_ui_en && (tile_row == r_aim_row)) ? COL_RETICLE : COL_THEME_P1;
            end else begin
                txt_col = pix_x - 10'd558;
                txt_color = (aim_ui_en && (tile_row == r_aim_row)) ? COL_RETICLE : COL_THEME_P2;
            end
        end

        // zone v: framed victory overlay text (centred on grid)
        else if (show_vic && in_vic_card) begin
            // v1: 2x winner headline (y = 212..225, x = 200..439)
            if ((pix_y >= 10'd212) && (pix_y < 10'd226) && (pix_x >= 10'd200) && (pix_x < 10'd440)) begin
                if ((mt_dx[3:1] >= 3'd1) && (mt_dx[3:1] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = (pix_y - 10'd212) >> 1;
                    txt_col = mt_dx[3:1] - 3'd1;
                    if (r_winner == WIN_P3) begin
                        txt_color = COL_THEME_M;
                        // "P3 MASTER WINS!"
                        case (mt_ch)
                            4'd0:  txt_char = "P"; 4'd1:  txt_char = "3";
                            4'd3:  txt_char = "M"; 4'd4:  txt_char = "A"; 4'd5:  txt_char = "S";
                            4'd6:  txt_char = "T"; 4'd7:  txt_char = "E"; 4'd8:  txt_char = "R";
                            4'd10: txt_char = "W"; 4'd11: txt_char = "I"; 4'd12: txt_char = "N";
                            4'd13: txt_char = "S"; 4'd14: txt_char = "!"; default: txt_char = " ";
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
            // v2: final hp summary line (1x, y = 250..256)
            else if ((pix_y >= 10'd250) && (pix_y < 10'd257) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd250;
                    txt_col = m8_dx[2:0] - 3'd1;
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
            // v3: return-to-menu prompt (1x, y = 270..276)
            else if ((pix_y >= 10'd270) && (pix_y < 10'd277) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd270;
                    txt_col = m8_dx[2:0] - 3'd1;
                    txt_color = VIEW_MASTER ? COL_CYAN : COL_GRAY;
                    if (VIEW_MASTER) begin
                        // "PRESS BTNC/ENTER FOR MAIN MENU"
                        case (m8_c)
                            6'd7:  txt_char = "P"; 6'd8:  txt_char = "R"; 6'd9:  txt_char = "E";
                            6'd10: txt_char = "S"; 6'd11: txt_char = "S";
                            6'd13: txt_char = "B"; 6'd14: txt_char = "T"; 6'd15: txt_char = "N";
                            6'd16: txt_char = "C"; 6'd17: txt_char = "/"; 6'd18: txt_char = "E";
                            6'd19: txt_char = "N"; 6'd20: txt_char = "T"; 6'd21: txt_char = "E";
                            6'd22: txt_char = "R";
                            6'd24: txt_char = "F"; 6'd25: txt_char = "O"; 6'd26: txt_char = "R";
                            6'd28: txt_char = "M"; 6'd29: txt_char = "A"; 6'd30: txt_char = "I";
                            6'd31: txt_char = "N";
                            6'd33: txt_char = "M"; 6'd34: txt_char = "E"; 6'd35: txt_char = "N";
                            6'd36: txt_char = "U"; default: txt_char = " ";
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

        // zone m: framed menu overlay text (inside grid when SCR_MENU)
        else if (show_menu && in_menu_card) begin
            // m1: 2x title "BATTLESHIP PLUS" (y = 148..161, x = 200..439)
            if ((pix_y >= 10'd148) && (pix_y < 10'd162) && (pix_x >= 10'd200) && (pix_x < 10'd440)) begin
                if ((mt_dx[3:1] >= 3'd1) && (mt_dx[3:1] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = (pix_y - 10'd148) >> 1;
                    txt_col = mt_dx[3:1] - 3'd1;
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
                    txt_en = 1'b1;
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
                    txt_en = 1'b1;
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
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd222;
                    txt_col = m8_dx[2:0] - 3'd1;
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
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd248;
                    txt_col = m8_dx[2:0] - 3'd1;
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
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd288;
                    txt_col = m8_dx[2:0] - 3'd1;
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
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd326;
                    txt_col = m8_dx[2:0] - 3'd1;
                    txt_color = r_easter_egg ? (anim_frame[4] ? COL_AMBER : COL_CYAN) : COL_GRAY;
                    if (r_easter_egg) begin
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
                        // "BTNL/R:MODE  BTNC:START  SW4:BOT"
                        case (m8_c)
                            6'd6:  txt_char = "B"; 6'd7:  txt_char = "T"; 6'd8:  txt_char = "N"; 6'd9:  txt_char = "L";
                            6'd10: txt_char = "/"; 6'd11: txt_char = "R"; 6'd12: txt_char = ":"; 6'd13: txt_char = "M";
                            6'd14: txt_char = "O"; 6'd15: txt_char = "D"; 6'd16: txt_char = "E";
                            6'd19: txt_char = "B"; 6'd20: txt_char = "T"; 6'd21: txt_char = "N"; 6'd22: txt_char = "C";
                            6'd23: txt_char = ":"; 6'd24: txt_char = "S"; 6'd25: txt_char = "T"; 6'd26: txt_char = "A";
                            6'd27: txt_char = "R"; 6'd28: txt_char = "T";
                            6'd31: txt_char = "S"; 6'd32: txt_char = "W"; 6'd33: txt_char = "4"; 6'd34: txt_char = ":";
                            6'd35: txt_char = "B"; 6'd36: txt_char = "O"; 6'd37: txt_char = "T";
                            default: txt_char = " ";
                        endcase
                    end
                end
            end
            // M4 (Slave): Controls Line 1 (y = 260..266)
            else if (!VIEW_MASTER && (pix_y >= 10'd260) && (pix_y < 10'd267) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd260;
                    txt_col = m8_dx[2:0] - 3'd1;
                    txt_color = COL_GREEN;
                    // "BTN/WASD:MOVE   SW4/R:ROTATE"
                    case (m8_c)
                        6'd8:  txt_char = "B"; 6'd9:  txt_char = "T"; 6'd10: txt_char = "N"; 6'd11: txt_char = "/";
                        6'd12: txt_char = "W"; 6'd13: txt_char = "A"; 6'd14: txt_char = "S"; 6'd15: txt_char = "D";
                        6'd16: txt_char = ":"; 6'd17: txt_char = "M"; 6'd18: txt_char = "O"; 6'd19: txt_char = "V";
                        6'd20: txt_char = "E";
                        6'd24: txt_char = "S"; 6'd25: txt_char = "W"; 6'd26: txt_char = "4"; 6'd27: txt_char = "/";
                        6'd28: txt_char = "R"; 6'd29: txt_char = ":"; 6'd30: txt_char = "R"; 6'd31: txt_char = "O";
                        6'd32: txt_char = "T"; 6'd33: txt_char = "A"; 6'd34: txt_char = "T"; 6'd35: txt_char = "E";
                        default: txt_char = " ";
                    endcase
                end
            end
            // M5 (Slave): Controls Line 2 (y = 278..284)
            else if (!VIEW_MASTER && (pix_y >= 10'd278) && (pix_y < 10'd285) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd278;
                    txt_col = m8_dx[2:0] - 3'd1;
                    txt_color = COL_AMBER;
                    // "SW5/TAB:SHIP   BTNC/SPC:OK/FIRE"
                    case (m8_c)
                        6'd6:  txt_char = "S"; 6'd7:  txt_char = "W"; 6'd8:  txt_char = "5"; 6'd9:  txt_char = "/";
                        6'd10: txt_char = "T"; 6'd11: txt_char = "A"; 6'd12: txt_char = "B"; 6'd13: txt_char = ":";
                        6'd14: txt_char = "S"; 6'd15: txt_char = "H"; 6'd16: txt_char = "I"; 6'd17: txt_char = "P";
                        6'd21: txt_char = "B"; 6'd22: txt_char = "T"; 6'd23: txt_char = "N"; 6'd24: txt_char = "C";
                        6'd25: txt_char = "/"; 6'd26: txt_char = "S"; 6'd27: txt_char = "P"; 6'd28: txt_char = "C";
                        6'd29: txt_char = ":"; 6'd30: txt_char = "O"; 6'd31: txt_char = "K"; 6'd32: txt_char = "/";
                        6'd33: txt_char = "F"; 6'd34: txt_char = "I"; 6'd35: txt_char = "R"; 6'd36: txt_char = "E";
                        default: txt_char = " ";
                    endcase
                end
            end
            // M6 (Slave): Bottom Status Line (y = 316..322)
            else if (!VIEW_MASTER && (pix_y >= 10'd316) && (pix_y < 10'd323) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = pix_y - 10'd316;
                    txt_col = m8_dx[2:0] - 3'd1;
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

        // zone s: on-ship class labels (bb / cr / pb) on grid
        else if (in_ship_tag_box && (loc_y >= 5'd12) && (loc_y <= 5'd18)) begin
            if ((loc_x >= 5'd10) && (loc_x <= 5'd14)) begin
                txt_en = 1'b1;
                txt_row = loc_y - 5'd12;
                txt_col = loc_x - 5'd10;
                txt_char = (tile_ship_idx == SHIP_BB) ? "B" : ((tile_ship_idx == SHIP_CR) ? "C" : "P");
                txt_color = tile_ship_alive ? COL_AMBER : COL_GRAY;
            end else if ((loc_x >= 5'd17) && (loc_x <= 5'd21)) begin
                txt_en = 1'b1;
                txt_row = loc_y - 5'd12;
                txt_col = loc_x - 5'd17;
                txt_char = (tile_ship_idx == SHIP_CR) ? "R" : "B";
                txt_color = tile_ship_alive ? COL_AMBER : COL_GRAY;
            end
        end

        // zone e: bottom bar (y = 372..479)
        else if (VIEW_MASTER) begin
            // master slot 1 / slot 2 / charge headers (1x, y = 390..396)
            if ((pix_y >= 10'd390) && (pix_y < 10'd397) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = pix_y - 10'd390;
                txt_col = pix_x[2:0] - 3'd1;
                txt_color = COL_GRAY;
                if ((c8 >= 7'd5) && (c8 <= 7'd19)) begin
                    // "[BTNU/1] SLOT 1" (highlights cyan when charged)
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
                    // "[BTND/2] SLOT 2" (highlights cyan when charged)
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
            // Master Skill Card Names (2x scale, y = 412..425)
            else if ((pix_y >= 10'd412) && (pix_y < 10'd426) && (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = (pix_y - 10'd412) >> 1;
                txt_col = pix_x[3:1] - 3'd1;
                if ((c16 >= 6'd3) && (c16 <= 6'd10)) begin
                    txt_char = skill_char(r_slot0, c16 - 6'd3);
                    txt_color = skill_color(r_slot0);
                end else if ((c16 >= 6'd16) && (c16 <= 6'd23)) begin
                    txt_char = skill_char(r_slot1, c16 - 6'd16);
                    txt_color = skill_color(r_slot1);
                end
            end
            // Master Footer Pill + Keybind Legend (1x scale, y = 461..467)
            else if ((pix_y >= 10'd461) && (pix_y < 10'd468) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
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
                    // "BTNU:S1  BTND:S2  L/R:MODE  C:START  SW4:BOT"
                    case (c8)
                        7'd23: txt_char = "B"; 7'd24: txt_char = "T"; 7'd25: txt_char = "N"; 7'd26: txt_char = "U";
                        7'd27: txt_char = ":"; 7'd28: txt_char = "S"; 7'd29: txt_char = "1";
                        7'd32: txt_char = "B"; 7'd33: txt_char = "T"; 7'd34: txt_char = "N"; 7'd35: txt_char = "D";
                        7'd36: txt_char = ":"; 7'd37: txt_char = "S"; 7'd38: txt_char = "2";
                        7'd41: txt_char = "L"; 7'd42: txt_char = "/"; 7'd43: txt_char = "R"; 7'd44: txt_char = ":";
                        7'd45: txt_char = "M"; 7'd46: txt_char = "O"; 7'd47: txt_char = "D"; 7'd48: txt_char = "E";
                        7'd51: txt_char = "C"; 7'd52: txt_char = ":"; 7'd53: txt_char = "S"; 7'd54: txt_char = "T";
                        7'd55: txt_char = "A"; 7'd56: txt_char = "R"; 7'd57: txt_char = "T";
                        7'd60: txt_char = "S"; 7'd61: txt_char = "W"; 7'd62: txt_char = "4"; 7'd63: txt_char = ":";
                        7'd64: txt_char = "B"; 7'd65: txt_char = "O"; 7'd66: txt_char = "T";
                        default: txt_char = " ";
                    endcase
                end
            end
        end else begin
            // Slave PLACEMENT Action Button Labels (1x scale, y = 399..405)
            if (show_s_place_bar && (pix_y >= 10'd399) && (pix_y < 10'd406) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = pix_y - 10'd399;
                txt_col = pix_x[2:0] - 3'd1;
                if ((c8 >= 7'd8) && (c8 <= 7'd25)) begin
                    txt_color = COL_WHITE;
                    // "[SW5] SHIP:BB"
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
                    // "[SW4/R] ROTATE"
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
                        // "[BTNC/SPC] READY"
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
            // Slave Placement Sub-Status Line (1x, y = 431..437)
            else if (show_s_place_bar && (pix_y >= 10'd431) && (pix_y < 10'd438) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
                txt_row = pix_y - 10'd431;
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
                    // "BTNS:MOVE  SW5:NEXT SHIP  SW4:ROTATE  BTNC:READY"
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
            // Slave General Event Banner / Turn Status (2x scale, y = 404..417)
            else if (!show_s_place_bar && (pix_y >= 10'd404) && (pix_y < 10'd418) &&
                     (pix_x[3:1] >= 3'd1) && (pix_x[3:1] <= 3'd5)) begin
                txt_en = 1'b1;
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
            // Slave Footer Pill (Aim Coords / Board ID) + Keybind Legend (1x, y = 461..467)
            else if ((pix_y >= 10'd461) && (pix_y < 10'd468) && (pix_x[2:0] >= 3'd1) && (pix_x[2:0] <= 3'd5)) begin
                txt_en = 1'b1;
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
                    // "BTN/WASD:MOVE  SW5:SHIP  SW4/R:ROT  BTNC:FIRE"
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
