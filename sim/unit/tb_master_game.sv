`timescale 1ns / 1ps

// testbench: tb_master_game
// author:    Antoine (5588504)
// purpose:   verifies master_core across menu/placement, firing/re-fire and card charging,
//            all 4 global skills, fog-of-war filtering, resync, and victory/reset flows

module tb_master_game;

    `include "game_defs.vh"

    logic clk = 1'b0;
    logic rst_n;

    logic key_start, key_mode, key_slot0, key_slot1, key_esc;
    logic key_up, key_dn, key_lt, key_rt;

    // mock link_ctrl signals (short 3-cycle busy window to keep sim fast)
    logic link_p1_tx_req, link_p1_tx_busy, link_p1_rx_valid, link_ok_p1;
    logic [7:0] link_p1_tx_op, link_p1_rx_op;
    logic [39:0] link_p1_tx_pay, link_p1_rx_pay;

    logic link_p2_tx_req, link_p2_tx_busy, link_p2_rx_valid, link_ok_p2;
    logic [7:0] link_p2_tx_op, link_p2_rx_op;
    logic [39:0] link_p2_tx_pay, link_p2_rx_pay;

    // master global state outputs
    logic [71:0] ships_flat;
    logic [5:0] ships_alive;
    logic [2:0] p1_hp, p2_hp;
    logic [223:0] shot_marks;
    logic [1:0] screen, turn, winner;
    logic round_limit_en;
    logic [3:0] rounds_left;
    logic p1_ready, p2_ready, freeze_p1, freeze_p2;
    logic [2:0] slot0, slot1;
    logic charge_move_cnt;
    logic [1:0] last_skill;
    logic [3:0] last_skill_seq;
    logic [1:0] sonar_ttl;
    logic [3:0] sonar_p1_col, sonar_p2_col;
    logic [2:0] sonar_p1_row, sonar_p2_row;
    logic sonar_p1_det, sonar_p2_det;
    logic [3:0] aim_col;
    logic [2:0] aim_row;
    logic aim_active;

    always #5 clk = ~clk;

    master_core #(
        .HB_PERIOD(50_000), // scaled down for sim
        .PRNG_SEED(32'h1234_5678)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .key_start(key_start),
        .key_mode(key_mode),
        .key_slot0(key_slot0),
        .key_slot1(key_slot1),
        .key_esc(key_esc),
        .key_up(key_up),
        .key_dn(key_dn),
        .key_lt(key_lt),
        .key_rt(key_rt),
        .entropy_ext(8'h00),
        .link_p1_tx_req(link_p1_tx_req),
        .link_p1_tx_op(link_p1_tx_op),
        .link_p1_tx_pay(link_p1_tx_pay),
        .link_p1_tx_busy(link_p1_tx_busy),
        .link_p1_rx_valid(link_p1_rx_valid),
        .link_p1_rx_op(link_p1_rx_op),
        .link_p1_rx_pay(link_p1_rx_pay),
        .link_ok_p1(link_ok_p1),
        .link_p2_tx_req(link_p2_tx_req),
        .link_p2_tx_op(link_p2_tx_op),
        .link_p2_tx_pay(link_p2_tx_pay),
        .link_p2_tx_busy(link_p2_tx_busy),
        .link_p2_rx_valid(link_p2_rx_valid),
        .link_p2_rx_op(link_p2_rx_op),
        .link_p2_rx_pay(link_p2_rx_pay),
        .link_ok_p2(link_ok_p2),
        .ships_flat(ships_flat),
        .ships_alive(ships_alive),
        .p1_hp(p1_hp),
        .p2_hp(p2_hp),
        .shot_marks(shot_marks),
        .screen(screen),
        .turn(turn),
        .winner(winner),
        .round_limit_en(round_limit_en),
        .rounds_left(rounds_left),
        .p1_ready(p1_ready),
        .p2_ready(p2_ready),
        .freeze_p1(freeze_p1),
        .freeze_p2(freeze_p2),
        .slot0(slot0),
        .slot1(slot1),
        .charge_move_cnt(charge_move_cnt),
        .last_skill(last_skill),
        .last_skill_seq(last_skill_seq),
        .sonar_ttl(sonar_ttl),
        .sonar_p1_col(sonar_p1_col),
        .sonar_p1_row(sonar_p1_row),
        .sonar_p1_det(sonar_p1_det),
        .sonar_p2_col(sonar_p2_col),
        .sonar_p2_row(sonar_p2_row),
        .sonar_p2_det(sonar_p2_det),
        .aim_col(aim_col),
        .aim_row(aim_row),
        .aim_active(aim_active)
    );

    // tx busy responder, packet counters, and live fog-of-war check
    int err_cnt = 0;
    int p1_tx_cnt = 0, p2_tx_cnt = 0;
    int p1_shot_cnt = 0, p2_shot_cnt = 0;
    int p1_own_ship_cnt = 0, p1_enemy_ship_cnt = 0;
    int p2_own_ship_cnt = 0, p2_enemy_ship_cnt = 0;
    int p1_sonar_cnt = 0, p2_sonar_cnt = 0;
    int p1_marks_cnt = 0;
    logic [1:0] last_p1_shot_res, last_p2_shot_res;
    logic [39:0] last_p1_sonar_pay, last_p2_sonar_pay;
    logic [39:0] last_p1_sync_pay;

    logic [1:0] p1_busy_cnt, p2_busy_cnt;
    assign link_p1_tx_busy = (p1_busy_cnt != 2'd0);
    assign link_p2_tx_busy = (p2_busy_cnt != 2'd0);

    always @(posedge clk) begin
        if (!rst_n) begin
            p1_busy_cnt <= 2'd0;
            p2_busy_cnt <= 2'd0;
        end else begin
            if (link_p1_tx_req) begin
                p1_busy_cnt <= 2'd3;
                p1_tx_cnt = p1_tx_cnt + 1;
                if (link_p1_tx_op == OP_SHOT_RES) begin
                    p1_shot_cnt = p1_shot_cnt + 1;
                    last_p1_shot_res <= `SHOT_RESULT(link_p1_tx_pay);
                end else if (link_p1_tx_op == OP_SHIP_SYNC) begin
                    if (`SHIP_SYNC_ENEMY(link_p1_tx_pay)) begin
                        p1_enemy_ship_cnt = p1_enemy_ship_cnt + 1;
                        // alive enemy ships must never be sent before victory
                        if ((screen != SCR_VICTORY) && (`SHIP_SYNC_ALIVE(link_p1_tx_pay) == 1'b1)) begin
                            $error("Fog-of-war leak to P1: alive enemy ship sent in screen=%0d", screen);
                            err_cnt = err_cnt + 1;
                        end
                    end else begin
                        p1_own_ship_cnt = p1_own_ship_cnt + 1;
                    end
                end else if (link_p1_tx_op == OP_SONAR_SYNC) begin
                    p1_sonar_cnt = p1_sonar_cnt + 1;
                    last_p1_sonar_pay <= link_p1_tx_pay;
                end else if (link_p1_tx_op == OP_MARKS_SYNC) begin
                    p1_marks_cnt = p1_marks_cnt + 1;
                end else if (link_p1_tx_op == OP_SYNC_STATE) begin
                    last_p1_sync_pay <= link_p1_tx_pay;
                end
            end else if (p1_busy_cnt != 2'd0) begin
                p1_busy_cnt <= p1_busy_cnt - 2'd1;
            end

            if (link_p2_tx_req) begin
                p2_busy_cnt <= 2'd3;
                p2_tx_cnt = p2_tx_cnt + 1;
                if (link_p2_tx_op == OP_SHOT_RES) begin
                    p2_shot_cnt = p2_shot_cnt + 1;
                    last_p2_shot_res <= `SHOT_RESULT(link_p2_tx_pay);
                end else if (link_p2_tx_op == OP_SHIP_SYNC) begin
                    if (`SHIP_SYNC_ENEMY(link_p2_tx_pay)) begin
                        p2_enemy_ship_cnt = p2_enemy_ship_cnt + 1;
                        if ((screen != SCR_VICTORY) && (`SHIP_SYNC_ALIVE(link_p2_tx_pay) == 1'b1)) begin
                            $error("Fog-of-war leak to P2: alive enemy ship sent in screen=%0d", screen);
                            err_cnt = err_cnt + 1;
                        end
                    end else begin
                        p2_own_ship_cnt = p2_own_ship_cnt + 1;
                    end
                end else if (link_p2_tx_op == OP_SONAR_SYNC) begin
                    p2_sonar_cnt = p2_sonar_cnt + 1;
                    last_p2_sonar_pay <= link_p2_tx_pay;
                end
            end else if (p2_busy_cnt != 2'd0) begin
                p2_busy_cnt <= p2_busy_cnt - 2'd1;
            end
        end
    end

    // stimulus helper tasks
    task pulse_start();
        @(posedge clk);
        key_start <= 1'b1;
        @(posedge clk);
        key_start <= 1'b0;
        repeat (40) @(posedge clk);
    endtask

    task pulse_mode();
        @(posedge clk);
        key_mode <= 1'b1;
        @(posedge clk);
        key_mode <= 1'b0;
        repeat (20) @(posedge clk);
    endtask

    task pulse_esc();
        @(posedge clk);
        key_esc <= 1'b1;
        @(posedge clk);
        key_esc <= 1'b0;
        repeat (30) @(posedge clk);
    endtask

    task pulse_aim(input string dir);
        @(posedge clk);
        if (dir == "up") key_up <= 1'b1;
        else if (dir == "dn") key_dn <= 1'b1;
        else if (dir == "lt") key_lt <= 1'b1;
        else if (dir == "rt") key_rt <= 1'b1;
        @(posedge clk);
        key_up <= 1'b0;
        key_dn <= 1'b0;
        key_lt <= 1'b0;
        key_rt <= 1'b0;
        repeat (2) @(posedge clk);
    endtask

    task move_aim_to(input logic [3:0] tc, input logic [2:0] tr);
        while (aim_col < tc) pulse_aim("rt");
        while (aim_col > tc) pulse_aim("lt");
        while (aim_row < tr) pulse_aim("dn");
        while (aim_row > tr) pulse_aim("up");
    endtask

    task pulse_slot(input bit s1);
        @(posedge clk);
        if (s1) begin
            key_slot1 <= 1'b1;
        end else begin
            key_slot0 <= 1'b1;
        end
        @(posedge clk);
        key_slot0 <= 1'b0;
        key_slot1 <= 1'b0;
        repeat (60) @(posedge clk);
    endtask

    task send_p1(input logic [7:0] op, input logic [39:0] pay);
        @(posedge clk);
        link_p1_rx_op <= op;
        link_p1_rx_pay <= pay;
        link_p1_rx_valid <= 1'b1;
        @(posedge clk);
        link_p1_rx_valid <= 1'b0;
        repeat (40) @(posedge clk);
    endtask

    task send_p2(input logic [7:0] op, input logic [39:0] pay);
        @(posedge clk);
        link_p2_rx_op <= op;
        link_p2_rx_pay <= pay;
        link_p2_rx_valid <= 1'b1;
        @(posedge clk);
        link_p2_rx_valid <= 1'b0;
        repeat (40) @(posedge clk);
    endtask

    // returns 1 if any alive ship in the target fleet touches the 2x2 sonar box at (bc, br)
    function bit ground_truth_sonar(input bit p2_fleet, input logic [3:0] bc, input logic [2:0] br);
        int s, k, len, dc, dr, sc_i, sr_i, base;
        int c_i, r_i, bc_i, br_i;
        logic [1:0] d;
        base = p2_fleet ? 3 : 0;
        bc_i = bc;
        br_i = br;
        for (s = 0; s < 3; s++) begin
            if (ships_alive[base + s]) begin
                c_i = ships_flat[(base + s)*12 + 8 +: 4];
                r_i = ships_flat[(base + s)*12 + 5 +: 3];
                d = ships_flat[(base + s)*12 + 3 +: 2];
                len = (s == 0) ? 3 : 2;
                dc = (d == DIR_E) ? 1 : ((d == DIR_W) ? -1 : 0);
                dr = (d == DIR_S) ? 1 : ((d == DIR_N) ? -1 : 0);
                for (k = 0; k < len; k++) begin
                    sc_i = c_i + k * dc;
                    sr_i = r_i + k * dr;
                    if (sc_i >= bc_i && sc_i <= bc_i + 1 &&
                        sr_i >= br_i && sr_i <= br_i + 1) begin
                        return 1'b1;
                    end
                end
            end
        end
        return 1'b0;
    endfunction

    initial begin
        int prev_p1_own, prev_p2_own, prev_p1_enemy, prev_p1_snr, prev_p2_snr;
        logic [71:0] pre_ships;
        int moved_p1, moved_p2, s_i, dist_i;
        int c_old, r_old, c_new, r_new;
        logic [2:0] saved_slot0, saved_slot1;
        logic [3:0] pre_seq;
        bit exp_det_p1, exp_det_p2;

        rst_n = 1'b0;
        key_start = 1'b0;
        key_mode = 1'b0;
        key_slot0 = 1'b0;
        key_slot1 = 1'b0;
        key_esc = 1'b0;
        key_up = 1'b0;
        key_dn = 1'b0;
        key_lt = 1'b0;
        key_rt = 1'b0;
        link_p1_rx_valid = 1'b0;
        link_p1_rx_op = 8'd0;
        link_p1_rx_pay = 40'd0;
        link_p2_rx_valid = 1'b0;
        link_p2_rx_op = 8'd0;
        link_p2_rx_pay = 40'd0;
        link_ok_p1 = 1'b0;
        link_ok_p2 = 1'b0;

        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        repeat (10) @(posedge clk);

        // T1: menu mode toggle, link_ok gating, and placement validation
        if (screen !== SCR_MENU || round_limit_en !== 1'b1) begin
            $error("T1 bad reset state: screen=%0d rnd_en=%b", screen, round_limit_en);
            err_cnt++;
        end

        // toggle timed -> unlimited -> timed
        pulse_mode();
        if (round_limit_en !== 1'b0) begin
            $error("T1 mode toggle to unlimited failed");
            err_cnt++;
        end
        pulse_mode();
        if (round_limit_en !== 1'b1) begin
            $error("T1 mode toggle back to timed failed");
            err_cnt++;
        end

        // start should be blocked until both slave links are up
        pulse_start();
        if (screen !== SCR_MENU) begin
            $error("T1 started match while link_ok=0");
            err_cnt++;
        end

        link_ok_p1 = 1'b1;
        link_ok_p2 = 1'b1;
        prev_p1_own = p1_own_ship_cnt;
        prev_p2_own = p2_own_ship_cnt;
        pulse_start();
        if (screen !== SCR_PLACEMENT || (p1_own_ship_cnt - prev_p1_own) != 3 || (p2_own_ship_cnt - prev_p2_own) != 3) begin
            $error("T1 failed entering PLACEMENT or init ship sync: scr=%0d p1=%0d p2=%0d",
                   screen, p1_own_ship_cnt - prev_p1_own, p2_own_ship_cnt - prev_p2_own);
            err_cnt++;
        end

        // invalid P1 placement in P2's half (col=7) -> should be ignored
        send_p1(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_BB, DIR_E, 1'b1, 4'd7, 3'd0));
        if (p1_ready !== 1'b0) begin
            $error("T1 accepted out-of-half P1 placement");
            err_cnt++;
        end

        // invalid P2 placement overlapping default BB at (8,1) -> should be ignored
        send_p2(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_CR, DIR_E, 1'b1, 4'd8, 3'd1));
        if (p2_ready !== 1'b0) begin
            $error("T1 accepted overlapping P2 placement");
            err_cnt++;
        end

        // valid placements and ready flags for both players
        // P1: BB(1,1,E), CR(1,3,E), PB(1,5,E); P2: BB(8,1,E), CR(8,3,E), PB(8,5,E)
        send_p1(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_PB, DIR_E, 1'b1, 4'd1, 3'd5));
        if (p1_ready !== 1'b1 || screen !== SCR_PLACEMENT) begin
            $error("T1 P1 ready failed");
            err_cnt++;
        end
        send_p2(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_PB, DIR_E, 1'b1, 4'd8, 3'd5));
        if (screen !== SCR_BATTLE || turn !== TURN_P1 || rounds_left !== 4'd15) begin
            $error("T1 failed transition to BATTLE: scr=%0d turn=%0d rnds=%0d", screen, turn, rounds_left);
            err_cnt++;
        end

        // T2: firing rules, re-firing, sinking reveal, and 2-slot skill charging
        // out-of-turn fire from P2 -> ignored
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd1, 3'd1));
        if (turn !== TURN_P1 || p1_hp !== 3'd7) begin
            $error("T2 out-of-turn fire accepted");
            err_cnt++;
        end

        // wrong-half fire from P1 (col=2) -> ignored
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd2, 3'd1));
        if (turn !== TURN_P1) begin
            $error("T2 wrong-half fire accepted");
            err_cnt++;
        end

        // move 1: P1 misses at (13,7) -> charge_move_cnt=1, turn=P2
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd7));
        if (turn !== TURN_P2 || last_p1_shot_res !== SHOT_MISS || charge_move_cnt !== 1'b1 || slot0 !== SKILL_EMPTY) begin
            $error("T2 move 1 failed: turn=%0d res=%0d chg=%b s0=%0d", turn, last_p1_shot_res, charge_move_cnt, slot0);
            err_cnt++;
        end

        // move 2: P2 misses at (0,7) -> slot0 draws card (1..4), charge resets, rounds_left=14
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        if (turn !== TURN_P1 || slot0 < SKILL_SHOVE || slot0 > SKILL_SONAR || slot1 !== SKILL_EMPTY ||
            charge_move_cnt !== 1'b0 || rounds_left !== 4'd14) begin
            $error("T2 move 2 card draw failed: s0=%0d s1=%0d chg=%b rnds=%0d", slot0, slot1, charge_move_cnt, rounds_left);
            err_cnt++;
        end

        // move 3: P1 hits P2 PB seg 0 at (8,5) -> p2_hp=6, no enemy ship reveal yet
        prev_p1_enemy = p1_enemy_ship_cnt;
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd8, 3'd5));
        if (last_p1_shot_res !== SHOT_HIT || p2_hp !== 3'd6 || p1_enemy_ship_cnt != prev_p1_enemy) begin
            $error("T2 hit P2 PB failed: res=%0d hp=%0d enemy_sync=%0d", last_p1_shot_res, p2_hp, p1_enemy_ship_cnt);
            err_cnt++;
        end

        // move 4: P2 re-fires at previously missed (0,7) -> allowed, draws slot1 card
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        if (turn !== TURN_P1 || slot1 < SKILL_SHOVE || slot1 > SKILL_SONAR || charge_move_cnt !== 1'b0) begin
            $error("T2 move 4 re-fire/slot1 draw failed: turn=%0d s1=%0d chg=%b", turn, slot1, charge_move_cnt);
            err_cnt++;
        end

        // regression check: P1 re-fires at already-damaged P2 PB seg 0 (8,5) -> preserves MARK_HIT & SHOT_HIT, no extra damage
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd8, 3'd5));
        if (last_p1_shot_res !== SHOT_HIT || p2_hp !== 3'd6 ||
            shot_marks[(5 * 14 + 8) * 2 +: 2] !== MARK_HIT) begin
            $error("T2 re-fire damaged tile failed: res=%0d hp=%0d mark=%0d",
                   last_p1_shot_res, p2_hp, shot_marks[(5 * 14 + 8) * 2 +: 2]);
            err_cnt++;
        end
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd5)); // advance turn back to P1

        // moves 5 & 6: both slots full so charging should stay paused
        saved_slot0 = slot0;
        saved_slot1 = slot1;

        // move 5: P1 sinks P2 PB at (9,5) -> p2_hp=5, P1 receives sunk enemy SHIP_SYNC
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd9, 3'd5));
        if (last_p1_shot_res !== SHOT_SUNK || p2_hp !== 3'd5 || ships_alive[5] !== 1'b0 ||
            p1_enemy_ship_cnt != prev_p1_enemy + 1 || charge_move_cnt !== 1'b0) begin
            $error("T2 sink P2 PB failed: res=%0d hp=%0d alive5=%b enemy_cnt=%0d chg=%b",
                   last_p1_shot_res, p2_hp, ships_alive[5], p1_enemy_ship_cnt, charge_move_cnt);
            err_cnt++;
        end

        // move 6: P2 misses at (0,6) -> slots and charge counter unchanged
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd6));
        if (slot0 !== saved_slot0 || slot1 !== saved_slot1 || charge_move_cnt !== 1'b0) begin
            $error("T2 full slots overcharged");
            err_cnt++;
        end

        // T3a: recovery with no damaged alive ships (should be a no-op and not revive sunk PB)
        dut.u_state.slot0 = SKILL_RECOVERY;
        pre_seq = last_skill_seq;
        pulse_slot(1'b0);
        if (slot0 !== SKILL_EMPTY || p1_hp !== 3'd7 || p2_hp !== 3'd5 || ships_alive[5] !== 1'b0 ||
            last_skill_seq !== (pre_seq + 4'd1)) begin
            $error("T3a Recovery no-op/no-revive failed: p1_hp=%0d p2_hp=%0d alive5=%b", p1_hp, p2_hp, ships_alive[5]);
            err_cnt++;
        end

        // damage 1 segment on P2 CR (8,3) and 1 segment on P1 BB (1,1)
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd8, 3'd3)); // p2_hp 5 -> 4
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd1, 3'd1)); // p1_hp 7 -> 6
        if (p1_hp !== 3'd6 || p2_hp !== 3'd4) begin
            $error("T3a setup damage failed: p1=%0d p2=%0d", p1_hp, p2_hp);
            err_cnt++;
        end

        // cast recovery -> both fleets heal +1 HP and sync their own updated ship
        dut.u_state.slot0 = SKILL_RECOVERY;
        prev_p1_own = p1_own_ship_cnt;
        prev_p2_own = p2_own_ship_cnt;
        pulse_slot(1'b0);
        if (p1_hp !== 3'd7 || p2_hp !== 3'd5 || (p1_own_ship_cnt != prev_p1_own + 1) || (p2_own_ship_cnt != prev_p2_own + 1)) begin
            $error("T3a Recovery heal failed: p1_hp=%0d p2_hp=%0d", p1_hp, p2_hp);
            err_cnt++;
        end

        // T3b: shove moves exactly 1 ship per player by 1 tile without leaking enemy positions
        pre_ships = ships_flat;
        prev_p1_own = p1_own_ship_cnt;
        prev_p2_own = p2_own_ship_cnt;
        prev_p1_enemy = p1_enemy_ship_cnt;
        dut.u_state.slot0 = SKILL_SHOVE;
        pulse_slot(1'b0);

        moved_p1 = 0;
        moved_p2 = 0;
        for (s_i = 0; s_i < 3; s_i++) begin
            c_old = pre_ships[s_i*12 + 8 +: 4];
            r_old = pre_ships[s_i*12 + 5 +: 3];
            c_new = ships_flat[s_i*12 + 8 +: 4];
            r_new = ships_flat[s_i*12 + 5 +: 3];
            dist_i = ((c_new > c_old) ? (c_new - c_old) : (c_old - c_new)) +
                     ((r_new > r_old) ? (r_new - r_old) : (r_old - r_new));
            if (dist_i == 1) begin
                moved_p1++;
            end else if (dist_i > 1) begin
                $error("T3b P1 ship %0d jumped dist=%0d", s_i, dist_i);
                err_cnt++;
            end
        end
        for (s_i = 3; s_i < 6; s_i++) begin
            c_old = pre_ships[s_i*12 + 8 +: 4];
            r_old = pre_ships[s_i*12 + 5 +: 3];
            c_new = ships_flat[s_i*12 + 8 +: 4];
            r_new = ships_flat[s_i*12 + 5 +: 3];
            dist_i = ((c_new > c_old) ? (c_new - c_old) : (c_old - c_new)) +
                     ((r_new > r_old) ? (r_new - r_old) : (r_old - r_new));
            if (dist_i == 1) begin
                moved_p2++;
            end else if (dist_i > 1) begin
                $error("T3b P2 ship %0d jumped dist=%0d", s_i, dist_i);
                err_cnt++;
            end
        end
        if (moved_p1 != 1 || moved_p2 != 1 || p1_own_ship_cnt != prev_p1_own + 1 ||
            p2_own_ship_cnt != prev_p2_own + 1 || p1_enemy_ship_cnt != prev_p1_enemy) begin
            $error("T3b Shove failed: moved_p1=%0d moved_p2=%0d", moved_p1, moved_p2);
            err_cnt++;
        end

        // T3c: freeze (random target, no stacking while active, grants 2 shots in a row)
        dut.u_state.slot0 = SKILL_FREEZE;
        dut.u_state.slot1 = SKILL_FREEZE;
        pulse_slot(1'b0);
        if ((freeze_p1 ^ freeze_p2) !== 1'b1 || slot0 !== SKILL_EMPTY) begin
            $error("T3c Freeze cast failed: frz_p1=%b frz_p2=%b s0=%0d", freeze_p1, freeze_p2, slot0);
            err_cnt++;
        end

        // trying to cast a second freeze while one is active must leave slot1 intact
        pulse_slot(1'b1);
        if (slot1 !== SKILL_FREEZE) begin
            $error("T3c Freeze stacked/consumed while already active");
            err_cnt++;
        end

        // check double-turn behaviour depending on which player got frozen
        if (freeze_p2) begin
            // P1 fires -> P2 skipped -> still P1's turn
            send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd7));
            if (turn !== TURN_P1 || freeze_p2 !== 1'b0) begin
                $error("T3c Freeze P2 did not grant P1 2nd turn: turn=%0d frz_p2=%b", turn, freeze_p2);
                err_cnt++;
            end
            // P1 fires 2nd shot -> turn passes to P2
            send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd6));
            if (turn !== TURN_P2) begin
                $error("T3c turn did not return to P2");
                err_cnt++;
            end
            send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7)); // back to TURN_P1
        end else begin
            // freeze_p1 set: P1 fires -> P2 fires -> P1 skipped -> still P2's turn
            send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd7));
            send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
            if (turn !== TURN_P2 || freeze_p1 !== 1'b0) begin
                $error("T3c Freeze P1 did not grant P2 2nd turn: turn=%0d frz_p1=%b", turn, freeze_p1);
                err_cnt++;
            end
            send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd6)); // back to TURN_P1
        end

        // T3d: sonar detection check and 2-move TTL countdown
        prev_p1_snr = p1_sonar_cnt;
        prev_p2_snr = p2_sonar_cnt;
        dut.u_state.slot0 = SKILL_SONAR;
        pulse_slot(1'b0);

        exp_det_p1 = ground_truth_sonar(1'b1, sonar_p1_col, sonar_p1_row);
        exp_det_p2 = ground_truth_sonar(1'b0, sonar_p2_col, sonar_p2_row);

        if (sonar_ttl !== 2'd2 || p1_sonar_cnt != prev_p1_snr + 1 || p2_sonar_cnt != prev_p2_snr + 1 ||
            sonar_p1_det !== exp_det_p1 || sonar_p2_det !== exp_det_p2) begin
            $error("T3d Sonar failed: ttl=%0d p1_det=%b(exp %b) p2_det=%b(exp %b)",
                   sonar_ttl, sonar_p1_det, exp_det_p1, sonar_p2_det, exp_det_p2);
            err_cnt++;
        end

        // T4: RESYNC_REQ with active sonar and sunk P2 PB -> 3 own + 1 sunk enemy + 1 sonar + 8 marks rows
        prev_p1_own = p1_own_ship_cnt;
        prev_p1_enemy = p1_enemy_ship_cnt;
        prev_p1_snr = p1_sonar_cnt;
        p1_marks_cnt = 0;
        send_p1(OP_RESYNC_REQ, 40'd0);
        repeat (80) @(posedge clk);
        if ((p1_own_ship_cnt - prev_p1_own) != 3 || (p1_enemy_ship_cnt - prev_p1_enemy) != 1 ||
            (p1_sonar_cnt - prev_p1_snr) != 1 || p1_marks_cnt != 8) begin
            $error("T4 RESYNC_REQ burst wrong: own=%0d enemy=%0d snr=%0d marks=%0d",
                   p1_own_ship_cnt - prev_p1_own, p1_enemy_ship_cnt - prev_p1_enemy, p1_sonar_cnt - prev_p1_snr, p1_marks_cnt);
            err_cnt++;
        end

        // T3e: simultaneous ACT_FIRE + key_slot1 on the same clock edge
        dut.u_state.slot1 = SKILL_SHOVE;
        @(posedge clk);
        link_p1_rx_op <= OP_ACT_FIRE;
        link_p1_rx_pay <= `PACK_ACT_FIRE(4'd13, 3'd7);
        link_p1_rx_valid <= 1'b1;
        key_slot1 <= 1'b1;
        @(posedge clk);
        link_p1_rx_valid <= 1'b0;
        key_slot1 <= 1'b0;
        repeat (80) @(posedge clk);

        if (sonar_ttl !== 2'd1 || slot1 !== SKILL_EMPTY || turn !== TURN_P2) begin
            $error("T3e simultaneous fire+skill race failed: ttl=%0d s1=%0d turn=%0d", sonar_ttl, slot1, turn);
            err_cnt++;
        end

        // 2nd move should clear sonar_ttl to 0
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        if (sonar_ttl !== 2'd0) begin
            $error("T3d Sonar did not expire after 2 moves: ttl=%0d", sonar_ttl);
            err_cnt++;
        end

        // T3f: Player 3 tactical cursor bounds clamping and directed Freeze / Sonar targeting
        move_aim_to(4'd0, 3'd0);
        pulse_aim("lt");
        pulse_aim("up");
        if (aim_col !== 4'd0 || aim_row !== 3'd0 || aim_active !== 1'b1) begin
            $error("T3f P3 cursor underflow clamp failed: (%0d,%0d) act=%b", aim_col, aim_row, aim_active);
            err_cnt++;
        end
        move_aim_to(4'd13, 3'd7);
        pulse_aim("rt");
        pulse_aim("dn");
        if (aim_col !== 4'd13 || aim_row !== 3'd7) begin
            $error("T3f P3 cursor max clamp failed: (%0d,%0d)", aim_col, aim_row);
            err_cnt++;
        end

        // aim on P2 half (9,2) -> Freeze deterministically freezes P2
        move_aim_to(4'd9, 3'd2);
        dut.u_state.slot0 = SKILL_FREEZE;
        pulse_slot(1'b0);
        if (freeze_p2 !== 1'b1 || freeze_p1 !== 1'b0) begin
            $error("T3f P3 cursor-directed Freeze P2 failed: f1=%b f2=%b", freeze_p1, freeze_p2);
            err_cnt++;
        end
        // consume freeze_p2 via P1 shot (turn stays P1) then P1 shot -> P2 -> P1
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd7));
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd6));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));

        // aim on P1 half (2,2) -> Freeze deterministically freezes P1
        move_aim_to(4'd2, 3'd2);
        dut.u_state.slot0 = SKILL_FREEZE;
        pulse_slot(1'b0);
        if (freeze_p1 !== 1'b1 || freeze_p2 !== 1'b0) begin
            $error("T3f P3 cursor-directed Freeze P1 failed: f1=%b f2=%b", freeze_p1, freeze_p2);
            err_cnt++;
        end
        // consume freeze_p1: P1 -> P2 -> (P1 skipped) P2 -> P1
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd7));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd6));

        // aim at (8,1) -> Sonar anchors P1's 2x2 scan box at (8,1)
        move_aim_to(4'd8, 3'd1);
        dut.u_state.slot0 = SKILL_SONAR;
        pulse_slot(1'b0);
        if (sonar_p1_col !== 4'd8 || sonar_p1_row !== 3'd1) begin
            $error("T3f P3 cursor-directed Sonar anchor failed: got (%0d,%0d), exp (8,1)", sonar_p1_col, sonar_p1_row);
            err_cnt++;
        end

        // T5a: timed mode victory for Player 3 (Master) when match is prolonged to rounds_left == 0
        prev_p1_enemy = p1_enemy_ship_cnt;
        while (screen == SCR_BATTLE) begin
            if (turn == TURN_P1) begin
                send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd7));
            end else begin
                send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
            end
        end
        repeat (40) @(posedge clk);

        if (screen !== SCR_VICTORY || winner !== WIN_P3 || rounds_left !== 4'd0 ||
            (p1_enemy_ship_cnt - prev_p1_enemy) < 3) begin
            $error("T5a Timed P3 victory failed: scr=%0d win=%0d rnds=%0d rev=%0d",
                   screen, winner, rounds_left, p1_enemy_ship_cnt - prev_p1_enemy);
            err_cnt++;
        end

        // T5b: unlimited mode elimination victory and Esc soft-reset
        pulse_start(); // VICTORY -> MENU
        if (screen !== SCR_MENU) begin
            $error("T5b return to MENU failed");
            err_cnt++;
        end

        pulse_mode(); // switch to unlimited mode (round_limit_en = 0)
        if (round_limit_en !== 1'b0) begin
            $error("T5b unlimited mode toggle failed");
            err_cnt++;
        end

        pulse_start(); // MENU -> PLACEMENT
        send_p1(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_BB, DIR_E, 1'b1, 4'd1, 3'd1));
        send_p2(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_BB, DIR_E, 1'b1, 4'd8, 3'd1));

        // sink all 3 default P2 ships: BB(8,1..10,1), CR(8,3..9,3), PB(8,5..9,5)
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd8, 3'd1));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd9, 3'd1));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd10, 3'd1));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd8, 3'd3));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd9, 3'd3));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd8, 3'd5));
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7));
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd9, 3'd5)); // 7th hit -> P2 eliminated
        repeat (40) @(posedge clk);

        if (screen !== SCR_VICTORY || winner !== WIN_P1 || p2_hp !== 3'd0) begin
            $error("T5b Unlimited elimination victory failed: scr=%0d win=%0d p2_hp=%0d", screen, winner, p2_hp);
            err_cnt++;
        end

        // Esc soft-reset from BATTLE in Unlimited mode must keep rounds_left == 0
        pulse_start(); // MENU
        pulse_start(); // PLACEMENT
        send_p1(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_BB, DIR_E, 1'b1, 4'd1, 3'd1));
        send_p2(OP_PLACE_UPD, `PACK_PLACE_UPD(SHIP_BB, DIR_E, 1'b1, 4'd8, 3'd1));
        // Also verify P2 is not stalled if P1 disconnects mid-battle
        send_p1(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd13, 3'd7)); // turn -> P2
        link_ok_p1 = 1'b0;
        send_p2(OP_ACT_FIRE, `PACK_ACT_FIRE(4'd0, 3'd7)); // must resolve even with link_ok_p1=0
        if (turn !== TURN_P1) begin
            $error("T5c P2 fire stalled while link_ok_p1=0: turn=%0d", turn);
            err_cnt++;
        end
        link_ok_p1 = 1'b1;

        pulse_esc();
        if (screen !== SCR_MENU || p1_hp !== 3'd7 || p2_hp !== 3'd7 || slot0 !== SKILL_EMPTY || rounds_left !== 4'd0) begin
            $error("T5b Esc soft-reset failed: scr=%0d rnds=%0d", screen, rounds_left);
            err_cnt++;
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_master_game (0 errors)");
        end else begin
            $fatal(1, "FAIL: tb_master_game (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule