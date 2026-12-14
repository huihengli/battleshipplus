`timescale 1ns / 1ps
`default_nettype none

// module:  vga_overlay_text
// author:  Huiheng (5697826), Antoine (5588504)
// purpose: combinational text character and colour mapper for framed Menu and Victory
//          overlay cards (extracted from vga_hud_text for clean modular granularity)

module vga_overlay_text #(
    parameter [0:0] VIEW_MASTER = 1'b1,
    parameter [0:0] IS_P2 = 1'b0
)(
    input wire [9:0] pix_x,
    input wire [9:0] pix_y,
    input wire [7:0] anim_frame,

    input wire show_menu,
    input wire in_menu_card,
    input wire show_vic,
    input wire in_vic_card,

    input wire [1:0] r_winner,
    input wire r_round_lim_en,
    input wire [2:0] r_p1_hp,
    input wire [2:0] r_p2_hp,
    input wire r_link_ok_p1,
    input wire r_link_ok_p2,
    input wire r_easter_egg,

    output reg txt_en,
    output reg [6:0] txt_char,
    output reg [2:0] txt_row,
    output reg [2:0] txt_col,
    output reg [11:0] txt_color
);

    `include "game_defs.vh"

    localparam [11:0] COL_THEME_M = 12'h95F;
    localparam [11:0] COL_THEME_P1 = 12'h3AF;
    localparam [11:0] COL_THEME_P2 = 12'hF45;
    localparam [11:0] COL_WHITE = 12'hFFF;
    localparam [11:0] COL_GRAY = 12'h89A;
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

    wire [9:0] mt_dx = pix_x - 10'd200;
    wire [3:0] mt_ch = mt_dx[7:4];
    wire [9:0] m8_dx = pix_x - 10'd144;
    wire [5:0] m8_c = m8_dx[8:3];
    wire both_links_ok = r_link_ok_p1 && r_link_ok_p2;

    // explicit y-offsets to avoid implicit 10-bit to 3-bit width truncation
    wire [9:0] dy_v1 = pix_y - 10'd212;
    wire [9:0] dy_v2 = pix_y - 10'd250;
    wire [9:0] dy_v3 = pix_y - 10'd270;
    wire [9:0] dy_m1 = pix_y - 10'd148;
    wire [9:0] dy_m2 = pix_y - 10'd174;
    wire [9:0] dy_m3m = pix_y - 10'd216;
    wire [9:0] dy_m3s = pix_y - 10'd222;
    wire [9:0] dy_m4m = pix_y - 10'd248;
    wire [9:0] dy_m5m = pix_y - 10'd288;
    wire [9:0] dy_m6m = pix_y - 10'd326;
    wire [9:0] dy_m4s = pix_y - 10'd260;
    wire [9:0] dy_m5s = pix_y - 10'd278;
    wire [9:0] dy_m6s = pix_y - 10'd316;

    always @(*) begin
        txt_char = 7'd32;
        txt_row = 3'd0;
        txt_col = 3'd7;
        txt_en = 1'b0;
        txt_color = COL_WHITE;

        // zone v: framed victory overlay text (centred on grid)
        if (show_vic && in_vic_card) begin
            // v1: 2x winner headline (y = 212..225, x = 200..439)
            if ((pix_y >= 10'd212) && (pix_y < 10'd226) && (pix_x >= 10'd200) && (pix_x < 10'd440)) begin
                if ((mt_dx[3:1] >= 3'd1) && (mt_dx[3:1] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_v1[3:1];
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
                    txt_row = dy_v2[2:0];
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
                    txt_row = dy_v3[2:0];
                    txt_col = m8_dx[2:0] - 3'd1;
                    txt_color = VIEW_MASTER ? COL_CYAN : COL_GRAY;
                    if (VIEW_MASTER) begin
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
                    txt_row = dy_m1[3:1];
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
            // m2: subtitle line (1x, y = 174..180, x = 144..495)
            else if ((pix_y >= 10'd174) && (pix_y < 10'd181) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m2[2:0];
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
            // m3 (master): mode row (y = 216..222)
            else if (VIEW_MASTER && (pix_y >= 10'd216) && (pix_y < 10'd223) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m3m[2:0];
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
            // m3 (slave): live mode badge text (y = 222..228)
            else if (!VIEW_MASTER && (pix_y >= 10'd222) && (pix_y < 10'd229) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m3s[2:0];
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
            // m4 (master): link health line (y = 248..254)
            else if (VIEW_MASTER && (pix_y >= 10'd248) && (pix_y < 10'd255) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m4m[2:0];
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
            // m5 (master): start button text (y = 288..294)
            else if (VIEW_MASTER && (pix_y >= 10'd288) && (pix_y < 10'd295) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m5m[2:0];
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
            // m6 (master): hint / easter egg line (y = 326..332)
            else if (VIEW_MASTER && (pix_y >= 10'd326) && (pix_y < 10'd333) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m6m[2:0];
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
            // m4 (slave): controls line 1 (y = 260..266)
            else if (!VIEW_MASTER && (pix_y >= 10'd260) && (pix_y < 10'd267) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m4s[2:0];
                    txt_col = m8_dx[2:0] - 3'd1;
                    txt_color = COL_GREEN;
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
            // m5 (slave): controls line 2 (y = 278..284)
            else if (!VIEW_MASTER && (pix_y >= 10'd278) && (pix_y < 10'd285) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m5s[2:0];
                    txt_col = m8_dx[2:0] - 3'd1;
                    txt_color = COL_AMBER;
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
            // m6 (slave): bottom status line (y = 316..322)
            else if (!VIEW_MASTER && (pix_y >= 10'd316) && (pix_y < 10'd323) && (pix_x >= 10'd144) && (pix_x < 10'd496)) begin
                if ((m8_dx[2:0] >= 3'd1) && (m8_dx[2:0] <= 3'd5)) begin
                    txt_en = 1'b1;
                    txt_row = dy_m6s[2:0];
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
    end

endmodule

`default_nettype wire
