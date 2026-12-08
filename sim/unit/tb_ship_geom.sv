`timescale 1ns / 1ps

// testbench: tb_ship_geom
// purpose: verifies game_defs.vh payload pack/unpack macros, exhaustive ship_geom
//          footprint/bounds/hit-segment resolution, and ship_overlap checks.

module tb_ship_geom;

    `include "game_defs.vh"

    // DUT 1: ship_geom (primary)
    logic       owner_p2;
    logic [1:0] ship_idx;
    logic [3:0] bow_col;
    logic [2:0] bow_row;
    logic [1:0] dir;
    logic [3:0] qry_col;
    logic [2:0] qry_row;

    logic [1:0] ship_len;
    logic       seg2_en;
    logic [3:0] c0, c1, c2;
    logic [2:0] r0, r1, r2;
    logic       in_bounds;
    logic       qry_hit;
    logic [1:0] qry_seg;

    ship_geom dut_a (
        .owner_p2  (owner_p2),
        .ship_idx  (ship_idx),
        .bow_col   (bow_col),
        .bow_row   (bow_row),
        .dir       (dir),
        .qry_col   (qry_col),
        .qry_row   (qry_row),
        .ship_len  (ship_len),
        .seg2_en   (seg2_en),
        .c0        (c0),
        .r0        (r0),
        .c1        (c1),
        .r1        (r1),
        .c2        (c2),
        .r2        (r2),
        .in_bounds (in_bounds),
        .qry_hit   (qry_hit),
        .qry_seg   (qry_seg)
    );

    // DUT 2: second ship_geom + ship_overlap
    logic       b_owner_p2;
    logic [1:0] b_ship_idx;
    logic [3:0] b_bow_col;
    logic [2:0] b_bow_row;
    logic [1:0] b_dir;
    logic [1:0] b_ship_len;
    logic       b_seg2_en;
    logic [3:0] bc0, bc1, bc2;
    logic [2:0] br0, br1, br2;
    logic       b_in_bounds;
    logic       b_qry_hit_unused;
    logic [1:0] b_qry_seg_unused;
    logic       overlap;

    ship_geom dut_b (
        .owner_p2  (b_owner_p2),
        .ship_idx  (b_ship_idx),
        .bow_col   (b_bow_col),
        .bow_row   (b_bow_row),
        .dir       (b_dir),
        .qry_col   (4'd0),
        .qry_row   (3'd0),
        .ship_len  (b_ship_len),
        .seg2_en   (b_seg2_en),
        .c0        (bc0),
        .r0        (br0),
        .c1        (bc1),
        .r1        (br1),
        .c2        (bc2),
        .r2        (br2),
        .in_bounds (b_in_bounds),
        .qry_hit   (b_qry_hit_unused),
        .qry_seg   (b_qry_seg_unused)
    );

    ship_overlap dut_ov (
        .a_c0      (c0),
        .a_r0      (r0),
        .a_c1      (c1),
        .a_r1      (r1),
        .a_c2      (c2),
        .a_r2      (r2),
        .a_seg2_en (seg2_en),
        .b_c0      (bc0),
        .b_r0      (br0),
        .b_c1      (bc1),
        .b_r1      (br1),
        .b_c2      (bc2),
        .b_r2      (br2),
        .b_seg2_en (b_seg2_en),
        .overlap   (overlap)
    );

    int err_cnt = 0;

    task automatic check_macros();
        logic [39:0] p;
        begin
            // PLACE_UPD round-trip
            p = `PACK_PLACE_UPD(SHIP_PB, DIR_N, 1'b1, 4'd11, 3'd6);
            if (`PLACE_SHIP_IDX(p) !== SHIP_PB || `PLACE_DIR(p) !== DIR_N ||
                `PLACE_READY(p) !== 1'b1 || `PLACE_COL(p) !== 4'd11 || `PLACE_ROW(p) !== 3'd6) begin
                $error("PACK_PLACE_UPD mismatch: 0x%010h", p);
                err_cnt++;
            end

            // ACT_FIRE round-trip
            p = `PACK_ACT_FIRE(4'd13, 3'd7);
            if (`FIRE_COL(p) !== 4'd13 || `FIRE_ROW(p) !== 3'd7) begin
                $error("PACK_ACT_FIRE mismatch: 0x%010h", p);
                err_cnt++;
            end

            // SYNC_STATE round-trip
            p = `PACK_SYNC_STATE(SCR_BATTLE, TURN_P2, WIN_DRAW, 1'b1, 1'b0,
                                 4'd9, 1'b1, 1'b1, 1'b0, 1'b1,
                                 2'd2, 3'd5, 3'd6,
                                 SKILL_SONAR, SKILL_RECOVERY, LAST_FREEZE, 4'hA);
            if (`SYNC_SCREEN(p) !== SCR_BATTLE || `SYNC_TURN(p) !== TURN_P2 ||
                `SYNC_WINNER(p) !== WIN_DRAW || `SYNC_FREEZE_P1(p) !== 1'b1 ||
                `SYNC_FREEZE_P2(p) !== 1'b0 || `SYNC_ROUNDS_LEFT(p) !== 4'd9 ||
                `SYNC_ROUND_LIM_EN(p) !== 1'b1 || `SYNC_P1_READY(p) !== 1'b1 ||
                `SYNC_P2_READY(p) !== 1'b0 || `SYNC_CHARGE_CNT(p) !== 1'b1 ||
                `SYNC_SONAR_TTL(p) !== 2'd2 || `SYNC_P1_HP(p) !== 3'd5 ||
                `SYNC_P2_HP(p) !== 3'd6 || `SYNC_SLOT0(p) !== SKILL_SONAR ||
                `SYNC_SLOT1(p) !== SKILL_RECOVERY || `SYNC_LAST_SKILL(p) !== LAST_FREEZE ||
                `SYNC_LAST_SEQ(p) !== 4'hA) begin
                $error("PACK_SYNC_STATE mismatch: 0x%010h", p);
                err_cnt++;
            end

            // SHOT_RES round-trip
            p = `PACK_SHOT_RES(1'b1, 4'd4, 3'd5, SHOT_SUNK, SHIP_CR, 2'd0);
            if (`SHOT_SHOOTER_P2(p) !== 1'b1 || `SHOT_COL(p) !== 4'd4 ||
                `SHOT_ROW(p) !== 3'd5 || `SHOT_RESULT(p) !== SHOT_SUNK ||
                `SHOT_HIT_IDX(p) !== SHIP_CR || `SHOT_NEW_HP(p) !== 2'd0) begin
                $error("PACK_SHOT_RES mismatch: 0x%010h", p);
                err_cnt++;
            end

            // SHIP_SYNC round-trip
            p = `PACK_SHIP_SYNC(SHIP_BB, 1'b1, DIR_W, 3'b101, 1'b1, 4'd12, 3'd3);
            if (`SHIP_SYNC_IDX(p) !== SHIP_BB || `SHIP_SYNC_ENEMY(p) !== 1'b1 ||
                `SHIP_SYNC_DIR(p) !== DIR_W || `SHIP_SYNC_HMASK(p) !== 3'b101 ||
                `SHIP_SYNC_ALIVE(p) !== 1'b1 || `SHIP_SYNC_COL(p) !== 4'd12 ||
                `SHIP_SYNC_ROW(p) !== 3'd3) begin
                $error("PACK_SHIP_SYNC mismatch: 0x%010h", p);
                err_cnt++;
            end

            // SONAR_SYNC round-trip
            p = `PACK_SONAR_SYNC(1'b1, 4'd10, 3'd6, 1'b1);
            if (`SONAR_VALID(p) !== 1'b1 || `SONAR_COL(p) !== 4'd10 ||
                `SONAR_ROW(p) !== 3'd6 || `SONAR_DETECTED(p) !== 1'b1) begin
                $error("PACK_SONAR_SYNC mismatch: 0x%010h", p);
                err_cnt++;
            end
        end
    endtask

    initial begin
        int p2, idx, d, col, row;
        int dc, dr, exp_len, cmin, cmax;
        int ec0, er0, ec1, er1, ec2, er2;
        bit exp_ok;

        owner_p2   = 1'b0;
        ship_idx   = 2'd0;
        bow_col    = 4'd0;
        bow_row    = 3'd0;
        dir        = 2'd0;
        qry_col    = 4'd0;
        qry_row    = 3'd0;
        b_owner_p2 = 1'b0;
        b_ship_idx = 2'd1;
        b_bow_col  = 4'd0;
        b_bow_row  = 3'd0;
        b_dir      = 2'd0;

        // 1. Check all payload macros in game_defs.vh
        check_macros();

        // 2. Exhaustive sweep of ship_geom bounds & segment coordinates
        for (p2 = 0; p2 < 2; p2++) begin
            cmin = p2 ? 7 : 0;
            cmax = p2 ? 13 : 6;
            for (idx = 0; idx < 4; idx++) begin
                exp_len = (idx == 0) ? 3 : ((idx == 1 || idx == 2) ? 2 : 0);
                for (d = 0; d < 4; d++) begin
                    dc = (d == 0) ? 1 : ((d == 2) ? -1 : 0);
                    dr = (d == 1) ? 1 : ((d == 3) ? -1 : 0);
                    for (col = 0; col < 14; col++) begin
                        for (row = 0; row < 8; row++) begin
                            owner_p2 = p2[0];
                            ship_idx = idx[1:0];
                            dir      = d[1:0];
                            bow_col  = col[3:0];
                            bow_row  = row[2:0];
                            qry_col  = col[3:0];
                            qry_row  = row[2:0];
                            #1;

                            ec0 = col;        er0 = row;
                            ec1 = col + dc;   er1 = row + dr;
                            ec2 = col + 2*dc; er2 = row + 2*dr;

                            exp_ok = (idx <= 2) &&
                                     (ec0 >= cmin && ec0 <= cmax && er0 >= 0 && er0 <= 7) &&
                                     (ec1 >= cmin && ec1 <= cmax && er1 >= 0 && er1 <= 7) &&
                                     ((exp_len < 3) || (ec2 >= cmin && ec2 <= cmax && er2 >= 0 && er2 <= 7));

                            if (ship_len !== exp_len[1:0]) begin
                                $error("ship_len wrong idx=%0d got=%0d exp=%0d", idx, ship_len, exp_len);
                                err_cnt++;
                            end
                            if (in_bounds !== exp_ok) begin
                                $error("in_bounds mismatch p2=%0d idx=%0d dir=%0d (%0d,%0d) got=%b exp=%b",
                                       p2, idx, d, col, row, in_bounds, exp_ok);
                                err_cnt++;
                            end
                            if (exp_ok) begin
                                if (c0 !== ec0[3:0] || r0 !== er0[2:0] ||
                                    c1 !== ec1[3:0] || r1 !== er1[2:0] ||
                                    (seg2_en && (c2 !== ec2[3:0] || r2 !== er2[2:0]))) begin
                                    $error("coords wrong p2=%0d idx=%0d dir=%0d (%0d,%0d)", p2, idx, d, col, row);
                                    err_cnt++;
                                end
                                // Bow query must hit segment 0
                                if (!qry_hit || qry_seg !== 2'd0) begin
                                    $error("bow qry_hit failed at (%0d,%0d)", col, row);
                                    err_cnt++;
                                end
                            end else begin
                                // Out-of-bounds ship must never assert qry_hit
                                if (qry_hit !== 1'b0) begin
                                    $error("out-of-bounds ship asserted qry_hit at (%0d,%0d)", col, row);
                                    err_cnt++;
                                end
                            end
                        end
                    end
                end
            end
        end

        // 3. Detailed hit-segment query check on BB (len 3) and CR (len 2)
        owner_p2 = 1'b1;
        ship_idx = SHIP_BB;
        bow_col  = 4'd10;
        bow_row  = 3'd4;
        dir      = DIR_N; // occupies (10,4), (10,3), (10,2)
        qry_col  = 4'd10; qry_row = 3'd3; #1;
        if (!qry_hit || qry_seg !== 2'd1) begin $error("BB seg1 hit failed"); err_cnt++; end
        qry_col  = 4'd10; qry_row = 3'd2; #1;
        if (!qry_hit || qry_seg !== 2'd2) begin $error("BB seg2 hit failed"); err_cnt++; end
        qry_col  = 4'd10; qry_row = 3'd1; #1;
        if (qry_hit !== 1'b0) begin $error("BB adjacent miss failed"); err_cnt++; end

        // Length-2 ship must ignore theoretical seg2 tile (10,2)
        ship_idx = SHIP_CR; // occupies (10,4), (10,3) only
        qry_col  = 4'd10; qry_row = 3'd2; #1;
        if (qry_hit !== 1'b0) begin $error("CR falsely hit disabled seg2"); err_cnt++; end

        // 4. Overlap checks (including disabled seg2 false-positive guard)
        // Ship A: P1 CR at (2,2) DIR_E -> (2,2), (3,2); ghost seg2 would be (4,2)
        owner_p2 = 1'b0; ship_idx = SHIP_CR; bow_col = 4'd2; bow_row = 3'd2; dir = DIR_E;
        // Ship B: P1 PB at (4,2) DIR_S -> (4,2), (4,3) -> touches A's ghost seg2, must NOT overlap
        b_owner_p2 = 1'b0; b_ship_idx = SHIP_PB; b_bow_col = 4'd4; b_bow_row = 3'd2; b_dir = DIR_S;
        #1;
        if (overlap !== 1'b0) begin
            $error("false overlap on disabled seg2");
            err_cnt++;
        end

        // Change A to BB (len 3) -> now (4,2) IS occupied -> MUST overlap
        ship_idx = SHIP_BB;
        #1;
        if (overlap !== 1'b1) begin
            $error("missed overlap at BB tail (4,2)");
            err_cnt++;
        end

        // Move B to (4,3) DIR_S -> (4,3), (4,4) -> adjacent, must NOT overlap
        b_bow_row = 3'd3;
        #1;
        if (overlap !== 1'b0) begin
            $error("false overlap on adjacent ships");
            err_cnt++;
        end

        if (err_cnt == 0)
            $display("PASS: tb_ship_geom (macros + exhaustive geometry + overlap)");
        else
            $fatal(1, "FAIL: tb_ship_geom (%0d errors)", err_cnt);
        $finish;
    end

endmodule
