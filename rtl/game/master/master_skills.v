`timescale 1ns / 1ps
`default_nettype none

// module:  master_skills
// author:  Antoine (5588504)
// purpose: executes master's 4 global skills (shove, freeze, recovery, sonar);
//          shove searches up to 12 ship/direction candidates per player sequentially
//          using a 2-stage pipeline (prep -> eval) per candidate for clean 100 MHz timing closure

module master_skills (
    input wire clk,
    input wire rst_n,

    input wire start,
    input wire [2:0] skill_type,

    // player 3 (master) tactical targeting cursor (aim_en=1 directs freeze/sonar/shove/recovery)
    input wire aim_en,
    input wire [3:0] aim_col,
    input wire [2:0] aim_row,

    // read-only snapshots from master_state
    input wire [71:0] ships_flat, // 6 x {col[3:0], row[2:0], dir[1:0], hit_mask[2:0]}
    input wire [5:0] ships_alive, // [2:0]=p1, [5:3]=p2
    input wire [125:0] ships_seg_flat, // 6 x {c0, r0, c1, r1, c2, r2}

    // prng inputs from lfsr_prng
    input wire rand_coin,
    input wire [1:0] rand_dir_p1,
    input wire [1:0] rand_dir_p2,
    input wire [1:0] rand_ship_p1,
    input wire [1:0] rand_ship_p2,
    input wire [3:0] rand_sonar_p1_col,
    input wire [2:0] rand_sonar_p1_row,
    input wire [3:0] rand_sonar_p2_col,
    input wire [2:0] rand_sonar_p2_row,

    output wire busy,
    output reg done,
    output reg [2:0] done_skill,

    // shove outputs
    output reg p1_shove_ok,
    output reg [1:0] p1_shove_idx,
    output reg [3:0] p1_shove_col,
    output reg [2:0] p1_shove_row,
    output reg [1:0] p1_shove_dir,
    output reg [2:0] p1_shove_hmask,

    output reg p2_shove_ok,
    output reg [1:0] p2_shove_idx,
    output reg [3:0] p2_shove_col,
    output reg [2:0] p2_shove_row,
    output reg [1:0] p2_shove_dir,
    output reg [2:0] p2_shove_hmask,

    // freeze output
    output reg frz_target_p2,

    // recovery outputs
    output reg p1_rec_ok,
    output reg [1:0] p1_rec_idx,
    output reg [3:0] p1_rec_col,
    output reg [2:0] p1_rec_row,
    output reg [1:0] p1_rec_dir,
    output reg [2:0] p1_rec_new_hmask,

    output reg p2_rec_ok,
    output reg [1:0] p2_rec_idx,
    output reg [3:0] p2_rec_col,
    output reg [2:0] p2_rec_row,
    output reg [1:0] p2_rec_dir,
    output reg [2:0] p2_rec_new_hmask,

    // sonar outputs
    output reg [3:0] snr_p1_col,
    output reg [2:0] snr_p1_row,
    output reg snr_p1_det,
    output reg [3:0] snr_p2_col,
    output reg [2:0] snr_p2_row,
    output reg snr_p2_det
);

    `include "game_defs.vh"

    // unpack ship fields for easier indexing
    wire [3:0] sc [0:5];
    wire [2:0] sr [0:5];
    wire [1:0] sdir [0:5];
    wire [2:0] shm [0:5];

    wire [3:0] seg_c0 [0:5];
    wire [2:0] seg_r0 [0:5];
    wire [3:0] seg_c1 [0:5];
    wire [2:0] seg_r1 [0:5];
    wire [3:0] seg_c2 [0:5];
    wire [2:0] seg_r2 [0:5];

    genvar g;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_unpack
            assign sc[g] = ships_flat[g*12 + 8 +: 4];
            assign sr[g] = ships_flat[g*12 + 5 +: 3];
            assign sdir[g] = ships_flat[g*12 + 3 +: 2];
            assign shm[g] = ships_flat[g*12 + 0 +: 3];

            assign seg_c0[g] = ships_seg_flat[g*21 + 17 +: 4];
            assign seg_r0[g] = ships_seg_flat[g*21 + 14 +: 3];
            assign seg_c1[g] = ships_seg_flat[g*21 + 10 +: 4];
            assign seg_r1[g] = ships_seg_flat[g*21 + 7 +: 3];
            assign seg_c2[g] = ships_seg_flat[g*21 + 3 +: 4];
            assign seg_r2[g] = ships_seg_flat[g*21 + 0 +: 3];
        end
    endgenerate

    // (a + b) mod 3 for a, b in 0..2
    function [1:0] add_mod3;
        input [1:0] a;
        input [1:0] b;
        reg [2:0] sum;
        begin
            sum = {1'b0, a} + {1'b0, b};
            add_mod3 = (sum >= 3'd3) ? (sum - 3'd3) : sum[1:0];
        end
    endfunction

    // check if segment (c, r) lies inside 2x2 box anchored at (bc, br)
    function seg_in_2x2;
        input [3:0] c;
        input [2:0] r;
        input [3:0] bc;
        input [2:0] br;
        begin
            seg_in_2x2 = (c >= bc) && (c <= (bc + 4'd1)) &&
                         (r >= br) && (r <= (br + 3'd1));
        end
    endfunction

    // clear 1 damaged bit in hit_mask starting from preferred bit offset
    function [2:0] heal_one_bit;
        input [2:0] hm;
        input [1:0] pref;
        input is_bb;
        reg [1:0] b0, b1, b2;
        begin
            if (is_bb) begin
                b0 = (pref == 2'd3) ? 2'd0 : pref;
                b1 = add_mod3(b0, 2'd1);
                b2 = add_mod3(b0, 2'd2);
                if (hm[b0]) begin
                    heal_one_bit = hm & ~(3'b001 << b0);
                end else if (hm[b1]) begin
                    heal_one_bit = hm & ~(3'b001 << b1);
                end else if (hm[b2]) begin
                    heal_one_bit = hm & ~(3'b001 << b2);
                end else begin
                    heal_one_bit = hm;
                end
            end else begin
                if (hm[pref[0]]) begin
                    heal_one_bit = hm & ~(3'b001 << pref[0]);
                end else if (hm[~pref[0]]) begin
                    heal_one_bit = hm & ~(3'b001 << (~pref[0]));
                end else begin
                    heal_one_bit = hm;
                end
            end
        end
    endfunction

    // player 3 (master) tactical cursor targeting overrides when aim_en == 1
    wire aim_on_p2 = (aim_col >= P2_COL_MIN);

    // check if master cursor sits on a specific ship tile
    wire [5:0] aim_hits_ship;
    generate
        for (g = 0; g < 6; g = g + 1) begin : gen_aim_hit
            localparam [0:0] G_IS_BB = ((g == 0) || (g == 3)) ? 1'b1 : 1'b0;
            assign aim_hits_ship[g] =
                ((aim_col == seg_c0[g]) && (aim_row == seg_r0[g])) ||
                ((aim_col == seg_c1[g]) && (aim_row == seg_r1[g])) ||
                (G_IS_BB && (aim_col == seg_c2[g]) && (aim_row == seg_r2[g]));
        end
    endgenerate

    wire p1_aim_ship_hit = aim_en && !aim_on_p2 && (|aim_hits_ship[2:0]);
    wire [1:0] p1_aim_ship_idx = aim_hits_ship[0] ? SHIP_BB : (aim_hits_ship[1] ? SHIP_CR : SHIP_PB);
    wire p2_aim_ship_hit = aim_en && aim_on_p2 && (|aim_hits_ship[5:3]);
    wire [1:0] p2_aim_ship_idx = aim_hits_ship[3] ? SHIP_BB : (aim_hits_ship[4] ? SHIP_CR : SHIP_PB);

    wire [1:0] eff_ship_p1 = p1_aim_ship_hit ? p1_aim_ship_idx : rand_ship_p1;
    wire [1:0] eff_ship_p2 = p2_aim_ship_hit ? p2_aim_ship_idx : rand_ship_p2;
    wire eff_frz_p2 = aim_en ? aim_on_p2 : rand_coin;

    // clamped 2x2 sonar anchor from master cursor on targeted half
    wire [3:0] aim_snr_p1_col = (aim_col > SONAR_P1_COL_MAX) ? SONAR_P1_COL_MAX : aim_col;
    wire [3:0] aim_snr_p2_col = (aim_col > SONAR_P2_COL_MAX) ? SONAR_P2_COL_MAX : aim_col;
    wire [2:0] aim_snr_row = (aim_row > SONAR_ROW_MAX) ? SONAR_ROW_MAX : aim_row;

    wire [3:0] eff_snr_p1_col = (aim_en && aim_on_p2) ? aim_snr_p1_col : rand_sonar_p1_col;
    wire [2:0] eff_snr_p1_row = (aim_en && aim_on_p2) ? aim_snr_row : rand_sonar_p1_row;
    wire [3:0] eff_snr_p2_col = (aim_en && !aim_on_p2) ? aim_snr_p2_col : rand_sonar_p2_col;
    wire [2:0] eff_snr_p2_row = (aim_en && !aim_on_p2) ? aim_snr_row : rand_sonar_p2_row;

    // combinational sonar detection for p1 (scans p2: 3..5) and p2 (scans p1: 0..2)
    wire p1_det_s3 = ships_alive[3] && (
        seg_in_2x2(seg_c0[3], seg_r0[3], eff_snr_p1_col, eff_snr_p1_row) ||
        seg_in_2x2(seg_c1[3], seg_r1[3], eff_snr_p1_col, eff_snr_p1_row) ||
        seg_in_2x2(seg_c2[3], seg_r2[3], eff_snr_p1_col, eff_snr_p1_row));
    wire p1_det_s4 = ships_alive[4] && (
        seg_in_2x2(seg_c0[4], seg_r0[4], eff_snr_p1_col, eff_snr_p1_row) ||
        seg_in_2x2(seg_c1[4], seg_r1[4], eff_snr_p1_col, eff_snr_p1_row));
    wire p1_det_s5 = ships_alive[5] && (
        seg_in_2x2(seg_c0[5], seg_r0[5], eff_snr_p1_col, eff_snr_p1_row) ||
        seg_in_2x2(seg_c1[5], seg_r1[5], eff_snr_p1_col, eff_snr_p1_row));
    wire comb_p1_sonar_det = p1_det_s3 | p1_det_s4 | p1_det_s5;

    wire p2_det_s0 = ships_alive[0] && (
        seg_in_2x2(seg_c0[0], seg_r0[0], eff_snr_p2_col, eff_snr_p2_row) ||
        seg_in_2x2(seg_c1[0], seg_r1[0], eff_snr_p2_col, eff_snr_p2_row) ||
        seg_in_2x2(seg_c2[0], seg_r2[0], eff_snr_p2_col, eff_snr_p2_row));
    wire p2_det_s1 = ships_alive[1] && (
        seg_in_2x2(seg_c0[1], seg_r0[1], eff_snr_p2_col, eff_snr_p2_row) ||
        seg_in_2x2(seg_c1[1], seg_r1[1], eff_snr_p2_col, eff_snr_p2_row));
    wire p2_det_s2 = ships_alive[2] && (
        seg_in_2x2(seg_c0[2], seg_r0[2], eff_snr_p2_col, eff_snr_p2_row) ||
        seg_in_2x2(seg_c1[2], seg_r1[2], eff_snr_p2_col, eff_snr_p2_row));
    wire comb_p2_sonar_det = p2_det_s0 | p2_det_s1 | p2_det_s2;

    // combinational recovery candidate picker for p1 and p2
    wire [1:0] p1_r0 = eff_ship_p1;
    wire [1:0] p1_r1 = add_mod3(eff_ship_p1, 2'd1);
    wire [1:0] p1_r2 = add_mod3(eff_ship_p1, 2'd2);

    wire p1_dmg0 = ships_alive[p1_r0] && (shm[p1_r0] != 3'b000);
    wire p1_dmg1 = ships_alive[p1_r1] && (shm[p1_r1] != 3'b000);
    wire p1_dmg2 = ships_alive[p1_r2] && (shm[p1_r2] != 3'b000);

    wire comb_p1_rec_ok = p1_dmg0 | p1_dmg1 | p1_dmg2;
    wire [1:0] comb_p1_rec_idx = p1_dmg0 ? p1_r0 : (p1_dmg1 ? p1_r1 : p1_r2);
    wire [2:0] comb_p1_rec_hm = heal_one_bit(shm[comb_p1_rec_idx], rand_dir_p1, (comb_p1_rec_idx == SHIP_BB));

    wire [1:0] p2_r0 = eff_ship_p2;
    wire [1:0] p2_r1 = add_mod3(eff_ship_p2, 2'd1);
    wire [1:0] p2_r2 = add_mod3(eff_ship_p2, 2'd2);

    wire p2_dmg0 = ships_alive[p2_r0 + 3'd3] && (shm[p2_r0 + 3'd3] != 3'b000);
    wire p2_dmg1 = ships_alive[p2_r1 + 3'd3] && (shm[p2_r1 + 3'd3] != 3'b000);
    wire p2_dmg2 = ships_alive[p2_r2 + 3'd3] && (shm[p2_r2 + 3'd3] != 3'b000);

    wire comb_p2_rec_ok = p2_dmg0 | p2_dmg1 | p2_dmg2;
    wire [1:0] comb_p2_rec_idx = p2_dmg0 ? p2_r0 : (p2_dmg1 ? p2_r1 : p2_r2);
    wire [2:0] comb_p2_rec_hm = heal_one_bit(shm[comb_p2_rec_idx + 3'd3], rand_dir_p2, (comb_p2_rec_idx == SHIP_BB));

    // sequential shove search fsm (2 cycles per candidate: stage 1 prep -> stage 2 eval)
    localparam [1:0] ST_IDLE = 2'd0;
    localparam [1:0] ST_SHOVE_P1 = 2'd1;
    localparam [1:0] ST_SHOVE_P2 = 2'd2;

    reg [1:0] state;
    reg shv_eval; // 0 = latch candidate into pipeline regs, 1 = evaluate geometry/overlap
    reg [1:0] shv_base_ship_p1, shv_base_dir_p1;
    reg [1:0] shv_base_ship_p2, shv_base_dir_p2;
    reg [1:0] s_try; // 0..2
    reg [1:0] d_try; // 0..3

    assign busy = (state != ST_IDLE);

    // stage 1: candidate lookup and offset arithmetic
    wire cur_p2 = (state == ST_SHOVE_P2);
    wire [1:0] base_ship = cur_p2 ? shv_base_ship_p2 : shv_base_ship_p1;
    wire [1:0] base_dir = cur_p2 ? shv_base_dir_p2 : shv_base_dir_p1;
    wire [1:0] cand_idx = add_mod3(base_ship, s_try);
    wire [1:0] cand_mdir = base_dir + d_try; // wraps mod 4 clockwise (E->S->W->N)

    wire [2:0] cand_gidx = cur_p2 ? ({1'b0, cand_idx} + 3'd3) : {1'b0, cand_idx};
    wire cand_alive = ships_alive[cand_gidx];

    wire [3:0] cand_sc_base = ships_flat[cand_gidx*12 + 8 +: 4];
    wire [2:0] cand_sr_base = ships_flat[cand_gidx*12 + 5 +: 3];

    reg signed [4:0] cand_sc;
    reg signed [4:0] cand_sr;
    always @(*) begin
        case (cand_mdir)
            DIR_E: begin
                cand_sc = {1'b0, cand_sc_base} + 5'sd1;
                cand_sr = {2'b00, cand_sr_base};
            end
            DIR_S: begin
                cand_sc = {1'b0, cand_sc_base};
                cand_sr = {2'b00, cand_sr_base} + 5'sd1;
            end
            DIR_W: begin
                cand_sc = {1'b0, cand_sc_base} - 5'sd1;
                cand_sr = {2'b00, cand_sr_base};
            end
            DIR_N: begin
                cand_sc = {1'b0, cand_sc_base};
                cand_sr = {2'b00, cand_sr_base} - 5'sd1;
            end
            default: begin
                cand_sc = {1'b0, cand_sc_base};
                cand_sr = {2'b00, cand_sr_base};
            end
        endcase
    end

    wire [1:0] oth_a_local = (cand_idx == SHIP_BB) ? SHIP_CR : SHIP_BB;
    wire [1:0] oth_b_local = (cand_idx == SHIP_PB) ? SHIP_CR : SHIP_PB;
    wire [2:0] oth_a_gidx = cur_p2 ? ({1'b0, oth_a_local} + 3'd3) : {1'b0, oth_a_local};
    wire [2:0] oth_b_gidx = cur_p2 ? ({1'b0, oth_b_local} + 3'd3) : {1'b0, oth_b_local};
    wire oth_a_seg2 = (oth_a_local == SHIP_BB);
    wire oth_b_seg2 = (oth_b_local == SHIP_BB);

    // pipeline registers between stage 1 (lookup) and stage 2 (geom + overlap)
    reg p_cur_p2;
    reg [1:0] p_cand_idx;
    reg p_cand_alive;
    reg signed [4:0] p_cand_sc;
    reg signed [4:0] p_cand_sr;
    reg [1:0] p_cand_dir;
    reg [2:0] p_cand_hm;
    reg [2:0] p_oth_a_gidx, p_oth_b_gidx;
    reg p_oth_a_seg2, p_oth_b_seg2;

    // stage 2: bounds + geometry + overlap checks (purely from registered candidate)
    wire bow_in_grid = (p_cand_sc >= 5'sd0) && (p_cand_sc <= 5'sd13) &&
                       (p_cand_sr >= 5'sd0) && (p_cand_sr <= 5'sd7);

    wire [1:0] shv_len_unused;
    wire shv_seg2_en;
    wire [3:0] shv_c0, shv_c1, shv_c2;
    wire [2:0] shv_r0, shv_r1, shv_r2;
    wire shv_in_bounds;
    wire shv_qh_unused;
    wire [1:0] shv_qs_unused;

    ship_geom u_shove_geom (
        .owner_p2(p_cur_p2),
        .ship_idx(p_cand_idx),
        .bow_col(p_cand_sc[3:0]),
        .bow_row(p_cand_sr[2:0]),
        .dir(p_cand_dir),
        .qry_col(4'd0),
        .qry_row(3'd0),
        .ship_len(shv_len_unused),
        .seg2_en(shv_seg2_en),
        .c0(shv_c0),
        .r0(shv_r0),
        .c1(shv_c1),
        .r1(shv_r1),
        .c2(shv_c2),
        .r2(shv_r2),
        .in_bounds(shv_in_bounds),
        .qry_hit(shv_qh_unused),
        .qry_seg(shv_qs_unused)
    );

    wire shv_ov_a, shv_ov_b;

    ship_overlap u_shv_ov_a (
        .a_c0(shv_c0),
        .a_r0(shv_r0),
        .a_c1(shv_c1),
        .a_r1(shv_r1),
        .a_c2(shv_c2),
        .a_r2(shv_r2),
        .a_seg2_en(shv_seg2_en),
        .b_c0(seg_c0[p_oth_a_gidx]),
        .b_r0(seg_r0[p_oth_a_gidx]),
        .b_c1(seg_c1[p_oth_a_gidx]),
        .b_r1(seg_r1[p_oth_a_gidx]),
        .b_c2(seg_c2[p_oth_a_gidx]),
        .b_r2(seg_r2[p_oth_a_gidx]),
        .b_seg2_en(p_oth_a_seg2),
        .overlap(shv_ov_a)
    );

    ship_overlap u_shv_ov_b (
        .a_c0(shv_c0),
        .a_r0(shv_r0),
        .a_c1(shv_c1),
        .a_r1(shv_r1),
        .a_c2(shv_c2),
        .a_r2(shv_r2),
        .a_seg2_en(shv_seg2_en),
        .b_c0(seg_c0[p_oth_b_gidx]),
        .b_r0(seg_r0[p_oth_b_gidx]),
        .b_c1(seg_c1[p_oth_b_gidx]),
        .b_r1(seg_r1[p_oth_b_gidx]),
        .b_c2(seg_c2[p_oth_b_gidx]),
        .b_r2(seg_r2[p_oth_b_gidx]),
        .b_seg2_en(p_oth_b_seg2),
        .overlap(shv_ov_b)
    );

    wire shove_cand_valid = p_cand_alive && bow_in_grid && shv_in_bounds && !shv_ov_a && !shv_ov_b;

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= ST_IDLE;
            shv_eval <= 1'b0;
            done <= 1'b0;
            done_skill <= SKILL_EMPTY;
            shv_base_ship_p1 <= 2'd0;
            shv_base_dir_p1 <= 2'd0;
            shv_base_ship_p2 <= 2'd0;
            shv_base_dir_p2 <= 2'd0;
            s_try <= 2'd0;
            d_try <= 2'd0;

            p_cur_p2 <= 1'b0;
            p_cand_idx <= 2'd0;
            p_cand_alive <= 1'b0;
            p_cand_sc <= 5'sd0;
            p_cand_sr <= 5'sd0;
            p_cand_dir <= 2'd0;
            p_cand_hm <= 3'd0;
            p_oth_a_gidx <= 3'd0;
            p_oth_b_gidx <= 3'd0;
            p_oth_a_seg2 <= 1'b0;
            p_oth_b_seg2 <= 1'b0;

            p1_shove_ok <= 1'b0;
            p1_shove_idx <= 2'd0;
            p1_shove_col <= 4'd0;
            p1_shove_row <= 3'd0;
            p1_shove_dir <= 2'd0;
            p1_shove_hmask <= 3'd0;

            p2_shove_ok <= 1'b0;
            p2_shove_idx <= 2'd0;
            p2_shove_col <= 4'd0;
            p2_shove_row <= 3'd0;
            p2_shove_dir <= 2'd0;
            p2_shove_hmask <= 3'd0;

            frz_target_p2 <= 1'b0;

            p1_rec_ok <= 1'b0;
            p1_rec_idx <= 2'd0;
            p1_rec_col <= 4'd0;
            p1_rec_row <= 3'd0;
            p1_rec_dir <= 2'd0;
            p1_rec_new_hmask <= 3'd0;

            p2_rec_ok <= 1'b0;
            p2_rec_idx <= 2'd0;
            p2_rec_col <= 4'd0;
            p2_rec_row <= 3'd0;
            p2_rec_dir <= 2'd0;
            p2_rec_new_hmask <= 3'd0;

            snr_p1_col <= 4'd7;
            snr_p1_row <= 3'd0;
            snr_p1_det <= 1'b0;
            snr_p2_col <= 4'd0;
            snr_p2_row <= 3'd0;
            snr_p2_det <= 1'b0;
        end else begin
            done <= 1'b0;

            case (state)
                ST_IDLE: begin
                    shv_eval <= 1'b0;
                    if (start) begin
                        done_skill <= skill_type;
                        case (skill_type)
                            SKILL_SHOVE: begin
                                shv_base_ship_p1 <= eff_ship_p1;
                                shv_base_dir_p1 <= rand_dir_p1;
                                shv_base_ship_p2 <= eff_ship_p2;
                                shv_base_dir_p2 <= rand_dir_p2;
                                s_try <= 2'd0;
                                d_try <= 2'd0;
                                p1_shove_ok <= 1'b0;
                                p2_shove_ok <= 1'b0;
                                state <= ST_SHOVE_P1;
                            end

                            SKILL_FREEZE: begin
                                frz_target_p2 <= eff_frz_p2;
                                done <= 1'b1;
                            end

                            SKILL_RECOVERY: begin
                                p1_rec_ok <= comb_p1_rec_ok;
                                p1_rec_idx <= comb_p1_rec_idx;
                                p1_rec_col <= sc[comb_p1_rec_idx];
                                p1_rec_row <= sr[comb_p1_rec_idx];
                                p1_rec_dir <= sdir[comb_p1_rec_idx];
                                p1_rec_new_hmask <= comb_p1_rec_hm;

                                p2_rec_ok <= comb_p2_rec_ok;
                                p2_rec_idx <= comb_p2_rec_idx;
                                p2_rec_col <= sc[comb_p2_rec_idx + 3'd3];
                                p2_rec_row <= sr[comb_p2_rec_idx + 3'd3];
                                p2_rec_dir <= sdir[comb_p2_rec_idx + 3'd3];
                                p2_rec_new_hmask <= comb_p2_rec_hm;

                                done <= 1'b1;
                            end

                            SKILL_SONAR: begin
                                snr_p1_col <= eff_snr_p1_col;
                                snr_p1_row <= eff_snr_p1_row;
                                snr_p1_det <= comb_p1_sonar_det;

                                snr_p2_col <= eff_snr_p2_col;
                                snr_p2_row <= eff_snr_p2_row;
                                snr_p2_det <= comb_p2_sonar_det;

                                done <= 1'b1;
                            end

                            default: begin
                                done <= 1'b1;
                            end
                        endcase
                    end
                end

                ST_SHOVE_P1: begin
                    if (!shv_eval) begin
                        p_cur_p2 <= cur_p2;
                        p_cand_idx <= cand_idx;
                        p_cand_alive <= cand_alive;
                        p_cand_sc <= cand_sc;
                        p_cand_sr <= cand_sr;
                        p_cand_dir <= sdir[cand_gidx];
                        p_cand_hm <= shm[cand_gidx];
                        p_oth_a_gidx <= oth_a_gidx;
                        p_oth_b_gidx <= oth_b_gidx;
                        p_oth_a_seg2 <= oth_a_seg2;
                        p_oth_b_seg2 <= oth_b_seg2;
                        shv_eval <= 1'b1;
                    end else begin
                        shv_eval <= 1'b0;
                        if (shove_cand_valid) begin
                            p1_shove_ok <= 1'b1;
                            p1_shove_idx <= p_cand_idx;
                            p1_shove_col <= p_cand_sc[3:0];
                            p1_shove_row <= p_cand_sr[2:0];
                            p1_shove_dir <= p_cand_dir;
                            p1_shove_hmask <= p_cand_hm;
                            s_try <= 2'd0;
                            d_try <= 2'd0;
                            state <= ST_SHOVE_P2;
                        end else if (!p_cand_alive || (d_try == 2'd3)) begin
                            d_try <= 2'd0;
                            if (s_try == 2'd2) begin
                                p1_shove_ok <= 1'b0;
                                s_try <= 2'd0;
                                state <= ST_SHOVE_P2;
                            end else begin
                                s_try <= s_try + 2'd1;
                            end
                        end else begin
                            d_try <= d_try + 2'd1;
                        end
                    end
                end

                ST_SHOVE_P2: begin
                    if (!shv_eval) begin
                        p_cur_p2 <= cur_p2;
                        p_cand_idx <= cand_idx;
                        p_cand_alive <= cand_alive;
                        p_cand_sc <= cand_sc;
                        p_cand_sr <= cand_sr;
                        p_cand_dir <= sdir[cand_gidx];
                        p_cand_hm <= shm[cand_gidx];
                        p_oth_a_gidx <= oth_a_gidx;
                        p_oth_b_gidx <= oth_b_gidx;
                        p_oth_a_seg2 <= oth_a_seg2;
                        p_oth_b_seg2 <= oth_b_seg2;
                        shv_eval <= 1'b1;
                    end else begin
                        shv_eval <= 1'b0;
                        if (shove_cand_valid) begin
                            p2_shove_ok <= 1'b1;
                            p2_shove_idx <= p_cand_idx;
                            p2_shove_col <= p_cand_sc[3:0];
                            p2_shove_row <= p_cand_sr[2:0];
                            p2_shove_dir <= p_cand_dir;
                            p2_shove_hmask <= p_cand_hm;
                            state <= ST_IDLE;
                            done <= 1'b1;
                        end else if (!p_cand_alive || (d_try == 2'd3)) begin
                            d_try <= 2'd0;
                            if (s_try == 2'd2) begin
                                p2_shove_ok <= 1'b0;
                                state <= ST_IDLE;
                                done <= 1'b1;
                            end else begin
                                s_try <= s_try + 2'd1;
                            end
                        end else begin
                            d_try <= d_try + 2'd1;
                        end
                    end
                end

                default: begin
                    state <= ST_IDLE;
                    shv_eval <= 1'b0;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
