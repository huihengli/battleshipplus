`timescale 1ns / 1ps

// module:  seven_seg_mux
// author:  Huiheng (5697826)
// purpose: 8-digit active-low 7-segment display controller for nexys 4 ddr;
//          shows live game hud (telem_mode=0) or spi accelerometer x/y hex telemetry (telem_mode=1)

module seven_seg_mux #(
    parameter [0:0] VIEW_MASTER = 1'b1,
    parameter [0:0] IS_P2 = 1'b0
)(
    input wire clk,
    input wire rst_n,

    input wire telem_mode, // sw[3]: 0 = game hud, 1 = spi accel x/y hex
    input wire [1:0] screen,
    input wire [1:0] winner,
    input wire round_limit_en,
    input wire [3:0] rounds_left,
    input wire [2:0] p1_hp,
    input wire [2:0] p2_hp,
    input wire [1:0] sel_ship,
    input wire local_ready,
    input wire [3:0] aim_col,
    input wire [2:0] aim_row,
    input wire [7:0] acl_x,
    input wire [7:0] acl_y,

    output reg [6:0] seg, // active-low {cg, cf, ce, cd, cc, cb, ca}
    output reg dp, // active-low decimal point
    output reg [7:0] an // active-low digit anodes an[7:0] (an7=leftmost, an0=rightmost)
);

    `include "game_defs.vh"

    // 5-bit character glyph ids
    localparam [4:0] CH_0 = 5'd0;
    localparam [4:0] CH_1 = 5'd1;
    localparam [4:0] CH_2 = 5'd2;
    localparam [4:0] CH_3 = 5'd3;
    localparam [4:0] CH_4 = 5'd4;
    localparam [4:0] CH_5 = 5'd5;
    localparam [4:0] CH_6 = 5'd6;
    localparam [4:0] CH_7 = 5'd7;
    localparam [4:0] CH_8 = 5'd8;
    localparam [4:0] CH_9 = 5'd9;
    localparam [4:0] CH_A = 5'd10;
    localparam [4:0] CH_B = 5'd11;
    localparam [4:0] CH_C = 5'd12;
    localparam [4:0] CH_D = 5'd13;
    localparam [4:0] CH_E = 5'd14;
    localparam [4:0] CH_F = 5'd15;
    localparam [4:0] CH_P = 5'd16;
    localparam [4:0] CH_L = 5'd17;
    localparam [4:0] CH_U = 5'd18;
    localparam [4:0] CH_S = 5'd19;
    localparam [4:0] CH_R = 5'd20;
    localparam [4:0] CH_N = 5'd21;
    localparam [4:0] CH_Y = 5'd22;
    localparam [4:0] CH_H = 5'd23;
    localparam [4:0] CH_G = 5'd24;
    localparam [4:0] CH_I = 5'd25;
    localparam [4:0] CH_J = 5'd26;
    localparam [4:0] CH_DASH = 5'd27;
    localparam [4:0] CH_O = 5'd28;
    localparam [4:0] CH_BLK = 5'd31;

    // refresh counter: 100 MHz / 2^16 = 1.526 kHz digit scan (~190 Hz full refresh)
    reg [18:0] scan_cnt;
    always @(posedge clk) begin
        if (!rst_n) begin
            scan_cnt <= 19'd0;
        end else begin
            scan_cnt <= scan_cnt + 19'd1;
        end
    end
    wire [2:0] cur_dig = scan_cnt[18:16]; // 0 = an0 (rightmost) .. 7 = an7 (leftmost)

    wire [3:0] rnd_t = (rounds_left >= 4'd10) ? 4'd1 : 4'd0;
    wire [3:0] rnd_o = (rounds_left >= 4'd10) ? (rounds_left - 4'd10) : rounds_left;

    // map column 0..13 (a..n) to closest readable 7-seg glyph
    function [4:0] col_glyph;
        input [3:0] c;
        begin
            case (c)
                4'd0: col_glyph = CH_A;
                4'd1: col_glyph = CH_B;
                4'd2: col_glyph = CH_C;
                4'd3: col_glyph = CH_D;
                4'd4: col_glyph = CH_E;
                4'd5: col_glyph = CH_F;
                4'd6: col_glyph = CH_G;
                4'd7: col_glyph = CH_H;
                4'd8: col_glyph = CH_I;
                4'd9: col_glyph = CH_J;
                4'd10: col_glyph = CH_C; // fallback for K, shown with dp lit
                4'd11: col_glyph = CH_L;
                4'd12: col_glyph = CH_N; // fallback for M, shown with dp lit
                4'd13: col_glyph = CH_N;
                default: col_glyph = CH_DASH;
            endcase
        end
    endfunction

    reg [4:0] d7, d6, d5, d4, d3, d2, d1, d0;
    reg [7:0] dp_mask; // 1 = light decimal point on that digit

    always @(*) begin
        d7 = CH_BLK;
        d6 = CH_BLK;
        d5 = CH_BLK;
        d4 = CH_BLK;
        d3 = CH_BLK;
        d2 = CH_BLK;
        d1 = CH_BLK;
        d0 = CH_BLK;
        dp_mask = 8'b0000_0000;

        if (telem_mode) begin
            // live spi accelerometer hex telemetry: "Ac XX-YY"
            d7 = CH_A;
            d6 = CH_C;
            d5 = CH_BLK;
            d4 = {1'b0, acl_x[7:4]};
            d3 = {1'b0, acl_x[3:0]};
            d2 = CH_DASH;
            d1 = {1'b0, acl_y[7:4]};
            d0 = {1'b0, acl_y[3:0]};
            dp_mask = 8'b0000_1000;
        end else begin
            case (screen)
                SCR_MENU: begin
                    // "bPLUS 15" or "bPLUS UL"
                    d7 = CH_B;
                    d6 = CH_P;
                    d5 = CH_L;
                    d4 = CH_U;
                    d3 = CH_S;
                    d2 = CH_BLK;
                    d1 = round_limit_en ? CH_1 : CH_U;
                    d0 = round_limit_en ? CH_5 : CH_L;
                end
                SCR_PLACEMENT: begin
                    if (VIEW_MASTER) begin
                        // "PLAC P12"
                        d7 = CH_P;
                        d6 = CH_L;
                        d5 = CH_A;
                        d4 = CH_C;
                        d3 = CH_BLK;
                        d2 = CH_P;
                        d1 = CH_1;
                        d0 = CH_2;
                    end else begin
                        // ship class + rdy/plc (e.g. "bb rdY 1" or "Cr PLC 2")
                        d7 = (sel_ship == SHIP_BB) ? CH_B : ((sel_ship == SHIP_CR) ? CH_C : CH_P);
                        d6 = (sel_ship == SHIP_CR) ? CH_R : CH_B;
                        d5 = CH_BLK;
                        d4 = local_ready ? CH_R : CH_P;
                        d3 = local_ready ? CH_D : CH_L;
                        d2 = local_ready ? CH_Y : CH_C;
                        d1 = CH_BLK;
                        d0 = IS_P2 ? CH_2 : CH_1;
                    end
                end
                SCR_BATTLE: begin
                    if (VIEW_MASTER) begin
                        // "r15  7-7" (rounds left + p1 hp - p2 hp)
                        d7 = round_limit_en ? CH_R : CH_U;
                        d6 = round_limit_en ? {1'b0, rnd_t} : CH_N;
                        d5 = round_limit_en ? {1'b0, rnd_o} : CH_L;
                        d4 = CH_BLK;
                        d3 = CH_BLK;
                        d2 = {2'b00, p1_hp};
                        d1 = CH_DASH;
                        d0 = {2'b00, p2_hp};
                    end else begin
                        // "C-4  7-7" (aim col/row + p1 hp - p2 hp)
                        d7 = col_glyph(aim_col);
                        d6 = CH_DASH;
                        d5 = {2'b00, aim_row} + 5'd1;
                        d4 = CH_BLK;
                        d3 = CH_BLK;
                        d2 = {2'b00, p1_hp};
                        d1 = CH_DASH;
                        d0 = {2'b00, p2_hp};
                        dp_mask = ((aim_col == 4'd10) || (aim_col == 4'd12)) ? 8'b1000_0000 : 8'b0000_0000;
                    end
                end
                default: begin
                    // SCR_VICTORY: "P1   7-0" or "drAU 4-4"
                    if (winner == WIN_DRAW) begin
                        d7 = CH_D;
                        d6 = CH_R;
                        d5 = CH_A;
                        d4 = CH_U;
                    end else begin
                        d7 = CH_P;
                        d6 = (winner == WIN_P1) ? CH_1 : CH_2;
                        d5 = CH_BLK;
                        d4 = CH_BLK;
                    end
                    d3 = CH_BLK;
                    d2 = {2'b00, p1_hp};
                    d1 = CH_DASH;
                    d0 = {2'b00, p2_hp};
                end
            endcase
        end
    end

    reg [4:0] active_ch;
    always @(*) begin
        an = 8'b1111_1111;
        an[cur_dig] = 1'b0;
        dp = ~dp_mask[cur_dig];
        case (cur_dig)
            3'd0: active_ch = d0;
            3'd1: active_ch = d1;
            3'd2: active_ch = d2;
            3'd3: active_ch = d3;
            3'd4: active_ch = d4;
            3'd5: active_ch = d5;
            3'd6: active_ch = d6;
            3'd7: active_ch = d7;
            default: active_ch = CH_BLK;
        endcase
    end

    // active-low 7-segment decode: {cg, cf, ce, cd, cc, cb, ca}
    always @(*) begin
        case (active_ch)
            CH_0: seg = 7'b1000000;
            CH_1: seg = 7'b1111001;
            CH_2: seg = 7'b0100100;
            CH_3: seg = 7'b0110000;
            CH_4: seg = 7'b0011001;
            CH_5: seg = 7'b0010010;
            CH_6: seg = 7'b0000010;
            CH_7: seg = 7'b1111000;
            CH_8: seg = 7'b0000000;
            CH_9: seg = 7'b0010000;
            CH_A: seg = 7'b0001000;
            CH_B: seg = 7'b0000011;
            CH_C: seg = 7'b1000110;
            CH_D: seg = 7'b0100001;
            CH_E: seg = 7'b0000110;
            CH_F: seg = 7'b0001110;
            CH_P: seg = 7'b0001100;
            CH_L: seg = 7'b1000111;
            CH_U: seg = 7'b1000001;
            CH_S: seg = 7'b0010010;
            CH_R: seg = 7'b0101111;
            CH_N: seg = 7'b0101011;
            CH_Y: seg = 7'b0010001;
            CH_H: seg = 7'b0001001;
            CH_G: seg = 7'b0010000;
            CH_I: seg = 7'b1111001;
            CH_J: seg = 7'b1100001;
            CH_DASH: seg = 7'b0111111;
            CH_O: seg = 7'b1000000;
            default: seg = 7'b1111111;
        endcase
    end

endmodule
