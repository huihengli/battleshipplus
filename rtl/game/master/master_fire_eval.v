`timescale 1ns / 1ps
`default_nettype none

// module:  master_fire_eval
// author:  Antoine (5588504), Huiheng (5697826)
// purpose: combinational shot hit/segment resolver extracted from master_game_fsm;
//          checks defender's 3 expanded ships against (fire_col, fire_row) and
//          computes fresh-hit status, updated hit_mask, and updated ship HP

module master_fire_eval (
    input wire act_from_p2, // 0 = p1 fired at p2 (ships 3..5), 1 = p2 fired at p1 (ships 0..2)
    input wire [3:0] fire_col,
    input wire [2:0] fire_row,
    input wire [71:0] ships_flat,
    input wire [11:0] ships_hp_flat,
    input wire [125:0] ships_seg_flat,

    output reg fresh_hit,
    output reg any_hit,
    output reg [1:0] hit_idx,
    output reg [2:0] new_hmask,
    output reg [1:0] new_hp
);

    `include "game_defs.vh"

    wire [3:0] seg_c0 [0:5];
    wire [2:0] seg_r0 [0:5];
    wire [3:0] seg_c1 [0:5];
    wire [2:0] seg_r1 [0:5];
    wire [3:0] seg_c2 [0:5];
    wire [2:0] seg_r2 [0:5];

    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_seg
            assign seg_c0[g] = ships_seg_flat[g*21 + 17 +: 4];
            assign seg_r0[g] = ships_seg_flat[g*21 + 14 +: 3];
            assign seg_c1[g] = ships_seg_flat[g*21 + 10 +: 4];
            assign seg_r1[g] = ships_seg_flat[g*21 + 7 +: 3];
            assign seg_c2[g] = ships_seg_flat[g*21 + 3 +: 4];
            assign seg_r2[g] = ships_seg_flat[g*21 + 0 +: 3];
        end
    endgenerate

    wire [2:0] def_g0 = act_from_p2 ? 3'd0 : 3'd3; // defender bb
    wire [2:0] def_g1 = act_from_p2 ? 3'd1 : 3'd4; // defender cr
    wire [2:0] def_g2 = act_from_p2 ? 3'd2 : 3'd5; // defender pb

    wire hit_s0_k0 = (fire_col == seg_c0[def_g0]) && (fire_row == seg_r0[def_g0]);
    wire hit_s0_k1 = (fire_col == seg_c1[def_g0]) && (fire_row == seg_r1[def_g0]);
    wire hit_s0_k2 = (fire_col == seg_c2[def_g0]) && (fire_row == seg_r2[def_g0]);

    wire hit_s1_k0 = (fire_col == seg_c0[def_g1]) && (fire_row == seg_r0[def_g1]);
    wire hit_s1_k1 = (fire_col == seg_c1[def_g1]) && (fire_row == seg_r1[def_g1]);

    wire hit_s2_k0 = (fire_col == seg_c0[def_g2]) && (fire_row == seg_r0[def_g2]);
    wire hit_s2_k1 = (fire_col == seg_c1[def_g2]) && (fire_row == seg_r1[def_g2]);

    wire [2:0] def_hm0 = ships_flat[def_g0*12 +: 3];
    wire [2:0] def_hm1 = ships_flat[def_g1*12 +: 3];
    wire [2:0] def_hm2 = ships_flat[def_g2*12 +: 3];
    wire [1:0] def_hp0 = ships_hp_flat[def_g0*2 +: 2];
    wire [1:0] def_hp1 = ships_hp_flat[def_g1*2 +: 2];
    wire [1:0] def_hp2 = ships_hp_flat[def_g2*2 +: 2];

    always @(*) begin
        fresh_hit = 1'b0;
        any_hit = 1'b0;
        hit_idx = SHIP_BB;
        new_hmask = 3'b000;
        new_hp = 2'd0;

        if (hit_s0_k0) begin
            any_hit = 1'b1;
            hit_idx = SHIP_BB;
            if (!def_hm0[0]) begin
                fresh_hit = 1'b1;
                new_hmask = def_hm0 | 3'b001;
                new_hp = def_hp0 - 2'd1;
            end else begin
                new_hmask = def_hm0;
                new_hp = def_hp0;
            end
        end else if (hit_s0_k1) begin
            any_hit = 1'b1;
            hit_idx = SHIP_BB;
            if (!def_hm0[1]) begin
                fresh_hit = 1'b1;
                new_hmask = def_hm0 | 3'b010;
                new_hp = def_hp0 - 2'd1;
            end else begin
                new_hmask = def_hm0;
                new_hp = def_hp0;
            end
        end else if (hit_s0_k2) begin
            any_hit = 1'b1;
            hit_idx = SHIP_BB;
            if (!def_hm0[2]) begin
                fresh_hit = 1'b1;
                new_hmask = def_hm0 | 3'b100;
                new_hp = def_hp0 - 2'd1;
            end else begin
                new_hmask = def_hm0;
                new_hp = def_hp0;
            end
        end else if (hit_s1_k0) begin
            any_hit = 1'b1;
            hit_idx = SHIP_CR;
            if (!def_hm1[0]) begin
                fresh_hit = 1'b1;
                new_hmask = def_hm1 | 3'b001;
                new_hp = def_hp1 - 2'd1;
            end else begin
                new_hmask = def_hm1;
                new_hp = def_hp1;
            end
        end else if (hit_s1_k1) begin
            any_hit = 1'b1;
            hit_idx = SHIP_CR;
            if (!def_hm1[1]) begin
                fresh_hit = 1'b1;
                new_hmask = def_hm1 | 3'b010;
                new_hp = def_hp1 - 2'd1;
            end else begin
                new_hmask = def_hm1;
                new_hp = def_hp1;
            end
        end else if (hit_s2_k0) begin
            any_hit = 1'b1;
            hit_idx = SHIP_PB;
            if (!def_hm2[0]) begin
                fresh_hit = 1'b1;
                new_hmask = def_hm2 | 3'b001;
                new_hp = def_hp2 - 2'd1;
            end else begin
                new_hmask = def_hm2;
                new_hp = def_hp2;
            end
        end else if (hit_s2_k1) begin
            any_hit = 1'b1;
            hit_idx = SHIP_PB;
            if (!def_hm2[1]) begin
                fresh_hit = 1'b1;
                new_hmask = def_hm2 | 3'b010;
                new_hp = def_hp2 - 2'd1;
            end else begin
                new_hmask = def_hm2;
                new_hp = def_hp2;
            end
        end
    end

endmodule

`default_nettype wire
