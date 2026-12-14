`timescale 1ns / 1ps

// testbench: tb_game_3board
// author:    Antoine (5588504), Huiheng (5697826), Kuku Dompreh (5707231)
// purpose:   end-to-end 3-board simulation (master, slave P1, slave P2) over UART and link_ctrl
//            with drifted clocks; tests bring-up, placement, skills, disconnect recovery, and full matches

module tb_game_3board;

    `include "game_defs.vh"

    // scaled-down timeouts so full 3-board UART matches complete in reasonable sim time
    localparam int SIM_IB_TO = 25_000; // 250 us
    localparam int SIM_ACK_TO = 250_000; // 2.5 ms
    localparam int SIM_LINK_TO = 1_000_000; // 10.0 ms
    localparam int SIM_HB_PERIOD = 300_000; // 3.0 ms master SYNC_STATE heartbeat
    localparam int SIM_KA_PERIOD = 350_000; // 3.5 ms slave keepalive
    localparam int SIM_BANNER_CYCLES = 1_000_000; // 10.0 ms slave event banner hold

    // 3 independent board clocks (+1% on slave 1, -1% on slave 2)
    logic clk_m = 1'b0;
    logic clk_s1 = 1'b0;
    logic clk_s2 = 1'b0;
    logic rst_n;

    always #5.00 clk_m = ~clk_m; // 100.0 MHz
    always #4.95 clk_s1 = ~clk_s1; // 101.0 MHz (+1%)
    always #5.05 clk_s2 = ~clk_s2; // 99.0 MHz (-1%)

    // fault injection switches
    logic cut_s1_to_m = 1'b0;
    logic cut_m_to_s1 = 1'b0;
    logic cut_s2_to_m = 1'b0;
    logic cut_m_to_s2 = 1'b0;

    // physical UART wires between boards
    logic m_p1_tx_pin, m_p1_rx_pin;
    logic m_p2_tx_pin, m_p2_rx_pin;
    logic s1_tx_pin, s1_rx_pin;
    logic s2_tx_pin, s2_rx_pin;

    assign m_p1_rx_pin = cut_s1_to_m ? 1'b1 : s1_tx_pin;
    assign s1_rx_pin = cut_m_to_s1 ? 1'b1 : m_p1_tx_pin;
    assign m_p2_rx_pin = cut_s2_to_m ? 1'b1 : s2_tx_pin;
    assign s2_rx_pin = cut_m_to_s2 ? 1'b1 : m_p2_tx_pin;

    // board 3: master (UART + link_ctrl x2 + master_core)
    logic m_rx_tick, m_tx_tick;

    logic m_p1_rx_sync, m_p1_u_tx_start, m_p1_u_tx_busy, m_p1_u_tx_done;
    logic [7:0] m_p1_u_tx_data, m_p1_u_rx_data;
    logic m_p1_u_rx_valid, m_p1_u_rx_ferr;
    logic m_p1_tx_req, m_p1_tx_busy, m_p1_rx_valid, m_p1_link_ok, m_p1_tx_fail;
    logic [7:0] m_p1_tx_op, m_p1_rx_op, m_p1_err_cnt;
    logic [39:0] m_p1_tx_pay, m_p1_rx_pay;

    logic m_p2_rx_sync, m_p2_u_tx_start, m_p2_u_tx_busy, m_p2_u_tx_done;
    logic [7:0] m_p2_u_tx_data, m_p2_u_rx_data;
    logic m_p2_u_rx_valid, m_p2_u_rx_ferr;
    logic m_p2_tx_req, m_p2_tx_busy, m_p2_rx_valid, m_p2_link_ok, m_p2_tx_fail;
    logic [7:0] m_p2_tx_op, m_p2_rx_op, m_p2_err_cnt;
    logic [39:0] m_p2_tx_pay, m_p2_rx_pay;

    logic m_key_start, m_key_mode, m_key_slot0, m_key_slot1, m_key_esc;
    logic m_key_up, m_key_dn, m_key_lt, m_key_rt;

    logic [71:0] m_ships_flat;
    logic [5:0] m_ships_alive;
    logic [2:0] m_p1_hp, m_p2_hp;
    logic [223:0] m_shot_marks;
    logic [1:0] m_screen, m_turn, m_winner;
    logic m_round_limit_en;
    logic [3:0] m_rounds_left;
    logic m_p1_ready, m_p2_ready, m_freeze_p1, m_freeze_p2;
    logic [2:0] m_slot0, m_slot1;
    logic m_charge_move_cnt;
    logic [1:0] m_last_skill;
    logic [3:0] m_last_skill_seq;
    logic [1:0] m_sonar_ttl;
    logic [3:0] m_sonar_p1_col, m_sonar_p2_col;
    logic [2:0] m_sonar_p1_row, m_sonar_p2_row;
    logic m_sonar_p1_det, m_sonar_p2_det;
    logic [3:0] m_aim_col;
    logic [2:0] m_aim_row;
    logic m_aim_active;

    baud_gen u_m_baud (
        .clk(clk_m),
        .rst_n(rst_n),
        .rx_tick(m_rx_tick),
        .tx_tick(m_tx_tick)
    );

    sync_2ff u_m_p1_sync (
        .clk(clk_m),
        .rst_n(rst_n),
        .async_in(m_p1_rx_pin),
        .sync_out(m_p1_rx_sync)
    );

    uart_tx u_m_p1_tx (
        .clk(clk_m),
        .rst_n(rst_n),
        .tx_tick(m_tx_tick),
        .tx_start(m_p1_u_tx_start),
        .tx_data(m_p1_u_tx_data),
        .tx_busy(m_p1_u_tx_busy),
        .tx_done(m_p1_u_tx_done),
        .uart_tx(m_p1_tx_pin)
    );

    uart_rx u_m_p1_rx (
        .clk(clk_m),
        .rst_n(rst_n),
        .rx_tick(m_rx_tick),
        .rx_sync(m_p1_rx_sync),
        .rx_data(m_p1_u_rx_data),
        .rx_valid(m_p1_u_rx_valid),
        .rx_frame_err(m_p1_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_m_link_p1 (
        .clk(clk_m),
        .rst_n(rst_n),
        .tx_start(m_p1_u_tx_start),
        .tx_data(m_p1_u_tx_data),
        .tx_busy(m_p1_u_tx_busy),
        .rx_data(m_p1_u_rx_data),
        .rx_valid(m_p1_u_rx_valid),
        .rx_frame_err(m_p1_u_rx_ferr),
        .pkt_tx_req(m_p1_tx_req),
        .pkt_tx_op(m_p1_tx_op),
        .pkt_tx_pay(m_p1_tx_pay),
        .pkt_tx_busy(m_p1_tx_busy),
        .pkt_rx_valid(m_p1_rx_valid),
        .pkt_rx_op(m_p1_rx_op),
        .pkt_rx_pay(m_p1_rx_pay),
        .link_ok(m_p1_link_ok),
        .link_err_cnt(m_p1_err_cnt),
        .pkt_tx_fail(m_p1_tx_fail)
    );

    sync_2ff u_m_p2_sync (
        .clk(clk_m),
        .rst_n(rst_n),
        .async_in(m_p2_rx_pin),
        .sync_out(m_p2_rx_sync)
    );

    uart_tx u_m_p2_tx (
        .clk(clk_m),
        .rst_n(rst_n),
        .tx_tick(m_tx_tick),
        .tx_start(m_p2_u_tx_start),
        .tx_data(m_p2_u_tx_data),
        .tx_busy(m_p2_u_tx_busy),
        .tx_done(m_p2_u_tx_done),
        .uart_tx(m_p2_tx_pin)
    );

    uart_rx u_m_p2_rx (
        .clk(clk_m),
        .rst_n(rst_n),
        .rx_tick(m_rx_tick),
        .rx_sync(m_p2_rx_sync),
        .rx_data(m_p2_u_rx_data),
        .rx_valid(m_p2_u_rx_valid),
        .rx_frame_err(m_p2_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_m_link_p2 (
        .clk(clk_m),
        .rst_n(rst_n),
        .tx_start(m_p2_u_tx_start),
        .tx_data(m_p2_u_tx_data),
        .tx_busy(m_p2_u_tx_busy),
        .rx_data(m_p2_u_rx_data),
        .rx_valid(m_p2_u_rx_valid),
        .rx_frame_err(m_p2_u_rx_ferr),
        .pkt_tx_req(m_p2_tx_req),
        .pkt_tx_op(m_p2_tx_op),
        .pkt_tx_pay(m_p2_tx_pay),
        .pkt_tx_busy(m_p2_tx_busy),
        .pkt_rx_valid(m_p2_rx_valid),
        .pkt_rx_op(m_p2_rx_op),
        .pkt_rx_pay(m_p2_rx_pay),
        .link_ok(m_p2_link_ok),
        .link_err_cnt(m_p2_err_cnt),
        .pkt_tx_fail(m_p2_tx_fail)
    );

    master_core #(
        .HB_PERIOD(SIM_HB_PERIOD),
        .PRNG_SEED(32'hCAFE_1234)
    ) u_master (
        .clk(clk_m),
        .rst_n(rst_n),
        .key_start(m_key_start),
        .key_mode(m_key_mode),
        .key_slot0(m_key_slot0),
        .key_slot1(m_key_slot1),
        .key_esc(m_key_esc),
        .key_up(m_key_up),
        .key_dn(m_key_dn),
        .key_lt(m_key_lt),
        .key_rt(m_key_rt),
        .entropy_ext(8'h00),
        .link_p1_tx_req(m_p1_tx_req),
        .link_p1_tx_op(m_p1_tx_op),
        .link_p1_tx_pay(m_p1_tx_pay),
        .link_p1_tx_busy(m_p1_tx_busy),
        .link_p1_rx_valid(m_p1_rx_valid),
        .link_p1_rx_op(m_p1_rx_op),
        .link_p1_rx_pay(m_p1_rx_pay),
        .link_ok_p1(m_p1_link_ok),
        .link_p2_tx_req(m_p2_tx_req),
        .link_p2_tx_op(m_p2_tx_op),
        .link_p2_tx_pay(m_p2_tx_pay),
        .link_p2_tx_busy(m_p2_tx_busy),
        .link_p2_rx_valid(m_p2_rx_valid),
        .link_p2_rx_op(m_p2_rx_op),
        .link_p2_rx_pay(m_p2_rx_pay),
        .link_ok_p2(m_p2_link_ok),
        .ships_flat(m_ships_flat),
        .ships_alive(m_ships_alive),
        .p1_hp(m_p1_hp),
        .p2_hp(m_p2_hp),
        .shot_marks(m_shot_marks),
        .screen(m_screen),
        .turn(m_turn),
        .winner(m_winner),
        .round_limit_en(m_round_limit_en),
        .rounds_left(m_rounds_left),
        .p1_ready(m_p1_ready),
        .p2_ready(m_p2_ready),
        .freeze_p1(m_freeze_p1),
        .freeze_p2(m_freeze_p2),
        .slot0(m_slot0),
        .slot1(m_slot1),
        .charge_move_cnt(m_charge_move_cnt),
        .last_skill(m_last_skill),
        .last_skill_seq(m_last_skill_seq),
        .sonar_ttl(m_sonar_ttl),
        .sonar_p1_col(m_sonar_p1_col),
        .sonar_p1_row(m_sonar_p1_row),
        .sonar_p1_det(m_sonar_p1_det),
        .sonar_p2_col(m_sonar_p2_col),
        .sonar_p2_row(m_sonar_p2_row),
        .sonar_p2_det(m_sonar_p2_det),
        .aim_col(m_aim_col),
        .aim_row(m_aim_row),
        .aim_active(m_aim_active)
    );

    // board 1: slave P1 (IS_P2 = 0)
    logic s1_rx_tick, s1_tx_tick;
    logic s1_rx_sync, s1_u_tx_start, s1_u_tx_busy, s1_u_tx_done;
    logic [7:0] s1_u_tx_data, s1_u_rx_data;
    logic s1_u_rx_valid, s1_u_rx_ferr;
    logic s1_tx_req, s1_tx_busy, s1_rx_valid, s1_link_ok, s1_tx_fail;
    logic [7:0] s1_tx_op, s1_rx_op, s1_err_cnt;
    logic [39:0] s1_tx_pay, s1_rx_pay;

    logic s1_key_up, s1_key_dn, s1_key_lt, s1_key_rt, s1_key_rot;
    logic s1_key_sel1, s1_key_sel2, s1_key_sel3, s1_key_tab, s1_key_ok;

    logic [35:0] s1_own_ships_flat, s1_enemy_ships_flat;
    logic [2:0] s1_own_ships_alive, s1_enemy_ships_alive, s1_enemy_ships_revealed;
    logic [223:0] s1_shot_marks;
    logic [1:0] s1_sel_ship;
    logic s1_local_ready;
    logic [3:0] s1_aim_col;
    logic [2:0] s1_aim_row;
    logic s1_fire_pending, s1_place_err_pulse;
    logic [1:0] s1_screen, s1_turn, s1_winner;
    logic s1_round_limit_en;
    logic [3:0] s1_rounds_left;
    logic s1_p1_ready, s1_p2_ready, s1_freeze_p1, s1_freeze_p2;
    logic [2:0] s1_p1_hp, s1_p2_hp;
    logic [2:0] s1_slot0, s1_slot1;
    logic s1_charge_move_cnt;
    logic [1:0] s1_last_skill;
    logic [3:0] s1_last_skill_seq;
    logic s1_sync_rx_seen;
    logic s1_sonar_valid, s1_sonar_det;
    logic [1:0] s1_sonar_ttl;
    logic [3:0] s1_sonar_col;
    logic [2:0] s1_sonar_row;
    logic s1_banner_pulse, s1_banner_active;
    logic [1:0] s1_banner_skill;
    logic s1_resync_busy;

    baud_gen u_s1_baud (
        .clk(clk_s1),
        .rst_n(rst_n),
        .rx_tick(s1_rx_tick),
        .tx_tick(s1_tx_tick)
    );

    sync_2ff u_s1_sync (
        .clk(clk_s1),
        .rst_n(rst_n),
        .async_in(s1_rx_pin),
        .sync_out(s1_rx_sync)
    );

    uart_tx u_s1_tx (
        .clk(clk_s1),
        .rst_n(rst_n),
        .tx_tick(s1_tx_tick),
        .tx_start(s1_u_tx_start),
        .tx_data(s1_u_tx_data),
        .tx_busy(s1_u_tx_busy),
        .tx_done(s1_u_tx_done),
        .uart_tx(s1_tx_pin)
    );

    uart_rx u_s1_rx (
        .clk(clk_s1),
        .rst_n(rst_n),
        .rx_tick(s1_rx_tick),
        .rx_sync(s1_rx_sync),
        .rx_data(s1_u_rx_data),
        .rx_valid(s1_u_rx_valid),
        .rx_frame_err(s1_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_s1_link (
        .clk(clk_s1),
        .rst_n(rst_n),
        .tx_start(s1_u_tx_start),
        .tx_data(s1_u_tx_data),
        .tx_busy(s1_u_tx_busy),
        .rx_data(s1_u_rx_data),
        .rx_valid(s1_u_rx_valid),
        .rx_frame_err(s1_u_rx_ferr),
        .pkt_tx_req(s1_tx_req),
        .pkt_tx_op(s1_tx_op),
        .pkt_tx_pay(s1_tx_pay),
        .pkt_tx_busy(s1_tx_busy),
        .pkt_rx_valid(s1_rx_valid),
        .pkt_rx_op(s1_rx_op),
        .pkt_rx_pay(s1_rx_pay),
        .link_ok(s1_link_ok),
        .link_err_cnt(s1_err_cnt),
        .pkt_tx_fail(s1_tx_fail)
    );

    slave_core #(
        .IS_P2(1'b0),
        .KA_PERIOD(SIM_KA_PERIOD),
        .BANNER_CYCLES(SIM_BANNER_CYCLES)
    ) u_slave_p1 (
        .clk(clk_s1),
        .rst_n(rst_n),
        .key_up(s1_key_up),
        .key_dn(s1_key_dn),
        .key_lt(s1_key_lt),
        .key_rt(s1_key_rt),
        .key_rot(s1_key_rot),
        .key_sel1(s1_key_sel1),
        .key_sel2(s1_key_sel2),
        .key_sel3(s1_key_sel3),
        .key_tab(s1_key_tab),
        .key_ok(s1_key_ok),
        .link_tx_req(s1_tx_req),
        .link_tx_op(s1_tx_op),
        .link_tx_pay(s1_tx_pay),
        .link_tx_busy(s1_tx_busy),
        .link_rx_valid(s1_rx_valid),
        .link_rx_op(s1_rx_op),
        .link_rx_pay(s1_rx_pay),
        .link_ok(s1_link_ok),
        .link_tx_fail(s1_tx_fail),
        .own_ships_flat(s1_own_ships_flat),
        .own_ships_alive(s1_own_ships_alive),
        .enemy_ships_flat(s1_enemy_ships_flat),
        .enemy_ships_alive(s1_enemy_ships_alive),
        .enemy_ships_revealed(s1_enemy_ships_revealed),
        .shot_marks(s1_shot_marks),
        .sel_ship(s1_sel_ship),
        .local_ready(s1_local_ready),
        .aim_col(s1_aim_col),
        .aim_row(s1_aim_row),
        .fire_pending(s1_fire_pending),
        .place_err_pulse(s1_place_err_pulse),
        .screen(s1_screen),
        .turn(s1_turn),
        .winner(s1_winner),
        .round_limit_en(s1_round_limit_en),
        .rounds_left(s1_rounds_left),
        .p1_ready(s1_p1_ready),
        .p2_ready(s1_p2_ready),
        .freeze_p1(s1_freeze_p1),
        .freeze_p2(s1_freeze_p2),
        .p1_hp(s1_p1_hp),
        .p2_hp(s1_p2_hp),
        .slot0(s1_slot0),
        .slot1(s1_slot1),
        .charge_move_cnt(s1_charge_move_cnt),
        .last_skill(s1_last_skill),
        .last_skill_seq(s1_last_skill_seq),
        .sync_rx_seen(s1_sync_rx_seen),
        .sonar_valid(s1_sonar_valid),
        .sonar_ttl(s1_sonar_ttl),
        .sonar_col(s1_sonar_col),
        .sonar_row(s1_sonar_row),
        .sonar_det(s1_sonar_det),
        .banner_pulse(s1_banner_pulse),
        .banner_active(s1_banner_active),
        .banner_skill(s1_banner_skill),
        .resync_busy(s1_resync_busy)
    );

    // board 2: slave P2 (IS_P2 = 1)
    logic s2_rx_tick, s2_tx_tick;
    logic s2_rx_sync, s2_u_tx_start, s2_u_tx_busy, s2_u_tx_done;
    logic [7:0] s2_u_tx_data, s2_u_rx_data;
    logic s2_u_rx_valid, s2_u_rx_ferr;
    logic s2_tx_req, s2_tx_busy, s2_rx_valid, s2_link_ok, s2_tx_fail;
    logic [7:0] s2_tx_op, s2_rx_op, s2_err_cnt;
    logic [39:0] s2_tx_pay, s2_rx_pay;

    logic s2_key_up, s2_key_dn, s2_key_lt, s2_key_rt, s2_key_rot;
    logic s2_key_sel1, s2_key_sel2, s2_key_sel3, s2_key_tab, s2_key_ok;

    logic [35:0] s2_own_ships_flat, s2_enemy_ships_flat;
    logic [2:0] s2_own_ships_alive, s2_enemy_ships_alive, s2_enemy_ships_revealed;
    logic [223:0] s2_shot_marks;
    logic [1:0] s2_sel_ship;
    logic s2_local_ready;
    logic [3:0] s2_aim_col;
    logic [2:0] s2_aim_row;
    logic s2_fire_pending, s2_place_err_pulse;
    logic [1:0] s2_screen, s2_turn, s2_winner;
    logic s2_round_limit_en;
    logic [3:0] s2_rounds_left;
    logic s2_p1_ready, s2_p2_ready, s2_freeze_p1, s2_freeze_p2;
    logic [2:0] s2_p1_hp, s2_p2_hp;
    logic [2:0] s2_slot0, s2_slot1;
    logic s2_charge_move_cnt;
    logic [1:0] s2_last_skill;
    logic [3:0] s2_last_skill_seq;
    logic s2_sync_rx_seen;
    logic s2_sonar_valid, s2_sonar_det;
    logic [1:0] s2_sonar_ttl;
    logic [3:0] s2_sonar_col;
    logic [2:0] s2_sonar_row;
    logic s2_banner_pulse, s2_banner_active;
    logic [1:0] s2_banner_skill;
    logic s2_resync_busy;

    baud_gen u_s2_baud (
        .clk(clk_s2),
        .rst_n(rst_n),
        .rx_tick(s2_rx_tick),
        .tx_tick(s2_tx_tick)
    );

    sync_2ff u_s2_sync (
        .clk(clk_s2),
        .rst_n(rst_n),
        .async_in(s2_rx_pin),
        .sync_out(s2_rx_sync)
    );

    uart_tx u_s2_tx (
        .clk(clk_s2),
        .rst_n(rst_n),
        .tx_tick(s2_tx_tick),
        .tx_start(s2_u_tx_start),
        .tx_data(s2_u_tx_data),
        .tx_busy(s2_u_tx_busy),
        .tx_done(s2_u_tx_done),
        .uart_tx(s2_tx_pin)
    );

    uart_rx u_s2_rx (
        .clk(clk_s2),
        .rst_n(rst_n),
        .rx_tick(s2_rx_tick),
        .rx_sync(s2_rx_sync),
        .rx_data(s2_u_rx_data),
        .rx_valid(s2_u_rx_valid),
        .rx_frame_err(s2_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_s2_link (
        .clk(clk_s2),
        .rst_n(rst_n),
        .tx_start(s2_u_tx_start),
        .tx_data(s2_u_tx_data),
        .tx_busy(s2_u_tx_busy),
        .rx_data(s2_u_rx_data),
        .rx_valid(s2_u_rx_valid),
        .rx_frame_err(s2_u_rx_ferr),
        .pkt_tx_req(s2_tx_req),
        .pkt_tx_op(s2_tx_op),
        .pkt_tx_pay(s2_tx_pay),
        .pkt_tx_busy(s2_tx_busy),
        .pkt_rx_valid(s2_rx_valid),
        .pkt_rx_op(s2_rx_op),
        .pkt_rx_pay(s2_rx_pay),
        .link_ok(s2_link_ok),
        .link_err_cnt(s2_err_cnt),
        .pkt_tx_fail(s2_tx_fail)
    );

    slave_core #(
        .IS_P2(1'b1),
        .KA_PERIOD(SIM_KA_PERIOD),
        .BANNER_CYCLES(SIM_BANNER_CYCLES)
    ) u_slave_p2 (
        .clk(clk_s2),
        .rst_n(rst_n),
        .key_up(s2_key_up),
        .key_dn(s2_key_dn),
        .key_lt(s2_key_lt),
        .key_rt(s2_key_rt),
        .key_rot(s2_key_rot),
        .key_sel1(s2_key_sel1),
        .key_sel2(s2_key_sel2),
        .key_sel3(s2_key_sel3),
        .key_tab(s2_key_tab),
        .key_ok(s2_key_ok),
        .link_tx_req(s2_tx_req),
        .link_tx_op(s2_tx_op),
        .link_tx_pay(s2_tx_pay),
        .link_tx_busy(s2_tx_busy),
        .link_rx_valid(s2_rx_valid),
        .link_rx_op(s2_rx_op),
        .link_rx_pay(s2_rx_pay),
        .link_ok(s2_link_ok),
        .link_tx_fail(s2_tx_fail),
        .own_ships_flat(s2_own_ships_flat),
        .own_ships_alive(s2_own_ships_alive),
        .enemy_ships_flat(s2_enemy_ships_flat),
        .enemy_ships_alive(s2_enemy_ships_alive),
        .enemy_ships_revealed(s2_enemy_ships_revealed),
        .shot_marks(s2_shot_marks),
        .sel_ship(s2_sel_ship),
        .local_ready(s2_local_ready),
        .aim_col(s2_aim_col),
        .aim_row(s2_aim_row),
        .fire_pending(s2_fire_pending),
        .place_err_pulse(s2_place_err_pulse),
        .screen(s2_screen),
        .turn(s2_turn),
        .winner(s2_winner),
        .round_limit_en(s2_round_limit_en),
        .rounds_left(s2_rounds_left),
        .p1_ready(s2_p1_ready),
        .p2_ready(s2_p2_ready),
        .freeze_p1(s2_freeze_p1),
        .freeze_p2(s2_freeze_p2),
        .p1_hp(s2_p1_hp),
        .p2_hp(s2_p2_hp),
        .slot0(s2_slot0),
        .slot1(s2_slot1),
        .charge_move_cnt(s2_charge_move_cnt),
        .last_skill(s2_last_skill),
        .last_skill_seq(s2_last_skill_seq),
        .sync_rx_seen(s2_sync_rx_seen),
        .sonar_valid(s2_sonar_valid),
        .sonar_ttl(s2_sonar_ttl),
        .sonar_col(s2_sonar_col),
        .sonar_row(s2_sonar_row),
        .sonar_det(s2_sonar_det),
        .banner_pulse(s2_banner_pulse),
        .banner_active(s2_banner_active),
        .banner_skill(s2_banner_skill),
        .resync_busy(s2_resync_busy)
    );

    // continuous fog-of-war and event monitors
    int err_cnt = 0;
    int s1_banner_cnt = 0;
    int s2_banner_cnt = 0;
    int s1_plc_err_cnt = 0;
    int m_p1_enemy_ship_tx = 0;
    int m_p2_enemy_ship_tx = 0;
    int s1_resync_tx_cnt = 0;

    always @(posedge clk_m) begin
        if (rst_n) begin
            if (m_p1_tx_req && (m_p1_tx_op == OP_SHIP_SYNC) && `SHIP_SYNC_ENEMY(m_p1_tx_pay)) begin
                m_p1_enemy_ship_tx++;
                if (`SHIP_SYNC_ALIVE(m_p1_tx_pay) && (m_screen != SCR_VICTORY)) begin
                    $error("FOG-OF-WAR VIOLATION on Link 1: Master sent alive enemy ship outside VICTORY!");
                    err_cnt++;
                end
            end
            if (m_p2_tx_req && (m_p2_tx_op == OP_SHIP_SYNC) && `SHIP_SYNC_ENEMY(m_p2_tx_pay)) begin
                m_p2_enemy_ship_tx++;
                if (`SHIP_SYNC_ALIVE(m_p2_tx_pay) && (m_screen != SCR_VICTORY)) begin
                    $error("FOG-OF-WAR VIOLATION on Link 2: Master sent alive enemy ship outside VICTORY!");
                    err_cnt++;
                end
            end
        end
    end

    always @(posedge clk_s1) begin
        if (rst_n) begin
            if (s1_banner_pulse) begin
                s1_banner_cnt++;
            end
            if (s1_place_err_pulse) begin
                s1_plc_err_cnt++;
            end
            if (s1_tx_req && (s1_tx_op == OP_RESYNC_REQ)) begin
                s1_resync_tx_cnt++;
            end
        end
    end

    always @(posedge clk_s2) begin
        if (rst_n) begin
            if (s2_banner_pulse) begin
                s2_banner_cnt++;
            end
        end
    end

    // helper tasks for key pulses, reticle navigation, settle wait, and board checks
    task pulse_m_start();
        begin
            @(posedge clk_m);
            m_key_start <= 1'b1;
            @(posedge clk_m);
            m_key_start <= 1'b0;
            repeat (5) @(posedge clk_m);
        end
    endtask

    task pulse_m_mode();
        begin
            @(posedge clk_m);
            m_key_mode <= 1'b1;
            @(posedge clk_m);
            m_key_mode <= 1'b0;
            repeat (5) @(posedge clk_m);
        end
    endtask

    task pulse_m_slot(input logic sl);
        begin
            @(posedge clk_m);
            if (!sl) begin
                m_key_slot0 <= 1'b1;
            end else begin
                m_key_slot1 <= 1'b1;
            end
            @(posedge clk_m);
            m_key_slot0 <= 1'b0;
            m_key_slot1 <= 1'b0;
            repeat (40) @(posedge clk_m);
        end
    endtask

    task pulse_m_esc();
        begin
            @(posedge clk_m);
            m_key_esc <= 1'b1;
            @(posedge clk_m);
            m_key_esc <= 1'b0;
            repeat (5) @(posedge clk_m);
        end
    endtask

    task pulse_m_aim(input string dir);
        begin
            @(posedge clk_m);
            if (dir == "up") m_key_up <= 1'b1;
            else if (dir == "dn") m_key_dn <= 1'b1;
            else if (dir == "lt") m_key_lt <= 1'b1;
            else if (dir == "rt") m_key_rt <= 1'b1;
            @(posedge clk_m);
            m_key_up <= 1'b0;
            m_key_dn <= 1'b0;
            m_key_lt <= 1'b0;
            m_key_rt <= 1'b0;
            repeat (3) @(posedge clk_m);
        end
    endtask

    task pulse_s1_key(input string k);
        begin
            @(posedge clk_s1);
            if (k == "up") s1_key_up <= 1'b1;
            else if (k == "dn") s1_key_dn <= 1'b1;
            else if (k == "lt") s1_key_lt <= 1'b1;
            else if (k == "rt") s1_key_rt <= 1'b1;
            else if (k == "rot") s1_key_rot <= 1'b1;
            else if (k == "sel1") s1_key_sel1 <= 1'b1;
            else if (k == "sel2") s1_key_sel2 <= 1'b1;
            else if (k == "sel3") s1_key_sel3 <= 1'b1;
            else if (k == "tab") s1_key_tab <= 1'b1;
            else if (k == "ok") s1_key_ok <= 1'b1;

            @(posedge clk_s1);
            s1_key_up <= 1'b0;
            s1_key_dn <= 1'b0;
            s1_key_lt <= 1'b0;
            s1_key_rt <= 1'b0;
            s1_key_rot <= 1'b0;
            s1_key_sel1 <= 1'b0;
            s1_key_sel2 <= 1'b0;
            s1_key_sel3 <= 1'b0;
            s1_key_tab <= 1'b0;
            s1_key_ok <= 1'b0;
            repeat (4) @(posedge clk_s1);
        end
    endtask

    task pulse_s2_key(input string k);
        begin
            @(posedge clk_s2);
            if (k == "up") s2_key_up <= 1'b1;
            else if (k == "dn") s2_key_dn <= 1'b1;
            else if (k == "lt") s2_key_lt <= 1'b1;
            else if (k == "rt") s2_key_rt <= 1'b1;
            else if (k == "rot") s2_key_rot <= 1'b1;
            else if (k == "sel1") s2_key_sel1 <= 1'b1;
            else if (k == "sel2") s2_key_sel2 <= 1'b1;
            else if (k == "sel3") s2_key_sel3 <= 1'b1;
            else if (k == "tab") s2_key_tab <= 1'b1;
            else if (k == "ok") s2_key_ok <= 1'b1;

            @(posedge clk_s2);
            s2_key_up <= 1'b0;
            s2_key_dn <= 1'b0;
            s2_key_lt <= 1'b0;
            s2_key_rt <= 1'b0;
            s2_key_rot <= 1'b0;
            s2_key_sel1 <= 1'b0;
            s2_key_sel2 <= 1'b0;
            s2_key_sel3 <= 1'b0;
            s2_key_tab <= 1'b0;
            s2_key_ok <= 1'b0;
            repeat (4) @(posedge clk_s2);
        end
    endtask

    // wait until all connected TX FIFOs and link_ctrl pipelines are drained
    task wait_all_settled(input string tag);
        int quiet;
        int guard;
        bit busy_any;
        begin
            quiet = 0;
            guard = 0;
            while (quiet < 5_000 && guard < 2_500_000) begin
                @(posedge clk_m);
                guard++;
                busy_any = 1'b0;
                if (!cut_m_to_s1 && !cut_s1_to_m) begin
                    if (m_p1_tx_busy || !u_master.u_bridge.p1_tx_empty || u_master.u_bridge.p1_rx_valid ||
                        s1_tx_busy || !u_slave_p1.u_bridge.tx_empty ||
                        (u_m_link_p1.phy_state != 2'd0) || (u_s1_link.phy_state != 2'd0) ||
                        (u_m_link_p1.rx_state != 1'b0) || (u_s1_link.rx_state != 1'b0) ||
                        u_m_link_p1.ack_pending || u_s1_link.ack_pending) begin
                        busy_any = 1'b1;
                    end
                end
                if (!cut_m_to_s2 && !cut_s2_to_m) begin
                    if (m_p2_tx_busy || !u_master.u_bridge.p2_tx_empty || u_master.u_bridge.p2_rx_valid ||
                        s2_tx_busy || !u_slave_p2.u_bridge.tx_empty ||
                        (u_m_link_p2.phy_state != 2'd0) || (u_s2_link.phy_state != 2'd0) ||
                        (u_m_link_p2.rx_state != 1'b0) || (u_s2_link.rx_state != 1'b0) ||
                        u_m_link_p2.ack_pending || u_s2_link.ack_pending) begin
                        busy_any = 1'b1;
                    end
                end
                if (u_master.u_fsm.fsm_st != 4'd0) begin
                    busy_any = 1'b1;
                end

                if (busy_any) begin
                    quiet = 0;
                end else begin
                    quiet++;
                end
            end
            if (guard >= 2_500_000) begin
                $error("TIMEOUT waiting for settle: %s", tag);
                err_cnt++;
            end
        end
    endtask

    task s1_aim_and_fire(input logic [3:0] col, input logic [2:0] row, input string tag);
        begin
            while (s1_aim_col < col) pulse_s1_key("rt");
            while (s1_aim_col > col) pulse_s1_key("lt");
            while (s1_aim_row < row) pulse_s1_key("dn");
            while (s1_aim_row > row) pulse_s1_key("up");
            if (s1_aim_col !== col || s1_aim_row !== row) begin
                $error("%s: S1 failed aiming to (%0d,%0d), got (%0d,%0d)", tag, col, row, s1_aim_col, s1_aim_row);
                err_cnt++;
            end
            pulse_s1_key("ok");
            wait_all_settled(tag);
        end
    endtask

    task s2_aim_and_fire(input logic [3:0] col, input logic [2:0] row, input string tag);
        begin
            while (s2_aim_col < col) pulse_s2_key("rt");
            while (s2_aim_col > col) pulse_s2_key("lt");
            while (s2_aim_row < row) pulse_s2_key("dn");
            while (s2_aim_row > row) pulse_s2_key("up");
            if (s2_aim_col !== col || s2_aim_row !== row) begin
                $error("%s: S2 failed aiming to (%0d,%0d), got (%0d,%0d)", tag, col, row, s2_aim_col, s2_aim_row);
                err_cnt++;
            end
            pulse_s2_key("ok");
            wait_all_settled(tag);
        end
    endtask

    // full 3-board consistency check (master vs slave P1 vs slave P2)
    task check_3board_consistency(input string tag, input bit check_marks);
        int i;
        begin
            // HUD fields on S1 and S2 must match master
            if (s1_screen !== m_screen || s1_turn !== m_turn || s1_winner !== m_winner ||
                s1_round_limit_en !== m_round_limit_en || s1_rounds_left !== m_rounds_left ||
                s1_p1_ready !== m_p1_ready || s1_p2_ready !== m_p2_ready ||
                s1_freeze_p1 !== m_freeze_p1 || s1_freeze_p2 !== m_freeze_p2 ||
                s1_p1_hp !== m_p1_hp || s1_p2_hp !== m_p2_hp ||
                s1_sonar_ttl !== m_sonar_ttl || s1_slot0 !== m_slot0 || s1_slot1 !== m_slot1 ||
                s1_charge_move_cnt !== m_charge_move_cnt || s1_last_skill_seq !== m_last_skill_seq) begin
                $error("%s: S1 HUD mismatch vs Master! scr=%0d/%0d trn=%0d/%0d hp=%0d,%0d/%0d,%0d rnd=%0d/%0d ttl=%0d/%0d seq=%0d/%0d",
                       tag, s1_screen, m_screen, s1_turn, m_turn, s1_p1_hp, s1_p2_hp, m_p1_hp, m_p2_hp,
                       s1_rounds_left, m_rounds_left, s1_sonar_ttl, m_sonar_ttl, s1_last_skill_seq, m_last_skill_seq);
                err_cnt++;
            end
            if (s2_screen !== m_screen || s2_turn !== m_turn || s2_winner !== m_winner ||
                s2_round_limit_en !== m_round_limit_en || s2_rounds_left !== m_rounds_left ||
                s2_p1_ready !== m_p1_ready || s2_p2_ready !== m_p2_ready ||
                s2_freeze_p1 !== m_freeze_p1 || s2_freeze_p2 !== m_freeze_p2 ||
                s2_p1_hp !== m_p1_hp || s2_p2_hp !== m_p2_hp ||
                s2_sonar_ttl !== m_sonar_ttl || s2_slot0 !== m_slot0 || s2_slot1 !== m_slot1 ||
                s2_charge_move_cnt !== m_charge_move_cnt || s2_last_skill_seq !== m_last_skill_seq) begin
                $error("%s: S2 HUD mismatch vs Master! scr=%0d/%0d trn=%0d/%0d hp=%0d,%0d/%0d,%0d rnd=%0d/%0d ttl=%0d/%0d seq=%0d/%0d",
                       tag, s2_screen, m_screen, s2_turn, m_turn, s2_p1_hp, s2_p2_hp, m_p1_hp, m_p2_hp,
                       s2_rounds_left, m_rounds_left, s2_sonar_ttl, m_sonar_ttl, s2_last_skill_seq, m_last_skill_seq);
                err_cnt++;
            end

            // own ships match master
            if (s1_own_ships_flat !== m_ships_flat[35:0] || s1_own_ships_alive !== m_ships_alive[2:0]) begin
                $error("%s: S1 own ships mismatch! s1=%09h/%b master=%09h/%b",
                       tag, s1_own_ships_flat, s1_own_ships_alive, m_ships_flat[35:0], m_ships_alive[2:0]);
                err_cnt++;
            end
            if (s2_own_ships_flat !== m_ships_flat[71:36] || s2_own_ships_alive !== m_ships_alive[5:3]) begin
                $error("%s: S2 own ships mismatch! s2=%09h/%b master=%09h/%b",
                       tag, s2_own_ships_flat, s2_own_ships_alive, m_ships_flat[71:36], m_ships_alive[5:3]);
                err_cnt++;
            end

            // fog-of-war and revealed enemy ship checks
            for (i = 0; i < 3; i++) begin
                if (!m_ships_alive[i + 3] || (m_screen == SCR_VICTORY)) begin
                    if (!s1_enemy_ships_revealed[i] ||
                        (s1_enemy_ships_flat[i * 12 +: 12] !== m_ships_flat[(i + 3) * 12 +: 12])) begin
                        $error("%s: S1 missing/mismatched revealed enemy ship %0d: rev=%b s1=%03h m=%03h",
                               tag, i, s1_enemy_ships_revealed[i],
                               s1_enemy_ships_flat[i * 12 +: 12], m_ships_flat[(i + 3) * 12 +: 12]);
                        err_cnt++;
                    end
                end else if (s1_enemy_ships_revealed[i]) begin
                    $error("%s: FOG-OF-WAR LEAK on S1! alive enemy ship %0d revealed outside VICTORY", tag, i);
                    err_cnt++;
                end

                if (!m_ships_alive[i] || (m_screen == SCR_VICTORY)) begin
                    if (!s2_enemy_ships_revealed[i] ||
                        (s2_enemy_ships_flat[i * 12 +: 12] !== m_ships_flat[i * 12 +: 12])) begin
                        $error("%s: S2 missing/mismatched revealed enemy ship %0d: rev=%b s2=%03h m=%03h",
                               tag, i, s2_enemy_ships_revealed[i],
                               s2_enemy_ships_flat[i * 12 +: 12], m_ships_flat[i * 12 +: 12]);
                        err_cnt++;
                    end
                end else if (s2_enemy_ships_revealed[i]) begin
                    $error("%s: FOG-OF-WAR LEAK on S2! alive enemy ship %0d revealed outside VICTORY", tag, i);
                    err_cnt++;
                end
            end

            // private sonar consistency
            if (m_sonar_ttl > 2'd0) begin
                if (!s1_sonar_valid || s1_sonar_col !== m_sonar_p1_col || s1_sonar_row !== m_sonar_p1_row || s1_sonar_det !== m_sonar_p1_det) begin
                    $error("%s: S1 sonar mismatch! s1=(%b,%0d,%0d,%b) m=(%0d,%0d,%b)",
                           tag, s1_sonar_valid, s1_sonar_col, s1_sonar_row, s1_sonar_det,
                           m_sonar_p1_col, m_sonar_p1_row, m_sonar_p1_det);
                    err_cnt++;
                end
                if (!s2_sonar_valid || s2_sonar_col !== m_sonar_p2_col || s2_sonar_row !== m_sonar_p2_row || s2_sonar_det !== m_sonar_p2_det) begin
                    $error("%s: S2 sonar mismatch! s2=(%b,%0d,%0d,%b) m=(%0d,%0d,%b)",
                           tag, s2_sonar_valid, s2_sonar_col, s2_sonar_row, s2_sonar_det,
                           m_sonar_p2_col, m_sonar_p2_row, m_sonar_p2_det);
                    err_cnt++;
                end
            end else begin
                if (s1_sonar_valid || s2_sonar_valid) begin
                    $error("%s: Sonar did not auto-hide when sonar_ttl==0! s1=%b s2=%b", tag, s1_sonar_valid, s2_sonar_valid);
                    err_cnt++;
                end
            end

            // shot marker grid consistency when connected continuously
            if (check_marks) begin
                if (s1_shot_marks !== m_shot_marks) begin
                    $error("%s: S1 shot_marks mismatch vs Master!", tag);
                    err_cnt++;
                end
                if (s2_shot_marks !== m_shot_marks) begin
                    $error("%s: S2 shot_marks mismatch vs Master!", tag);
                    err_cnt++;
                end
            end
        end
    endtask

    // read 2-bit shot mark at (col, row)
    function logic [1:0] get_mark(input logic [223:0] marks, input logic [3:0] c, input logic [2:0] r);
        int idx;
        begin
            idx = r * 14 + c;
            return marks[idx * 2 +: 2];
        end
    endfunction

    // unpack bow col/row/dir/hmask for a 12-bit packed ship
    function logic [3:0] ship_c(input logic [11:0] s);
        return s[11:8];
    endfunction

    function logic [2:0] ship_r(input logic [11:0] s);
        return s[7:5];
    endfunction

    function logic [1:0] ship_d(input logic [11:0] s);
        return s[4:3];
    endfunction

    function logic [2:0] ship_h(input logic [11:0] s);
        return s[2:0];
    endfunction

    // main test sequence
    initial begin
        int guard, i;
        int prev_s1_ban, prev_s2_ban, prev_en_tx1, prev_en_tx2, prev_resync;
        logic [71:0] pre_ships;
        logic [223:0] pre_s1_marks, pre_s2_marks;
        logic [3:0] moved_col, heal_col, saved_aim_c;
        logic [2:0] moved_row, heal_row, saved_aim_r;
        logic [1:0] moved_dir;
        int moved_idx, healed_idx;
        logic [1:0] saved_turn;
        logic [2:0] pre_hp;

        rst_n = 1'b0;
        m_key_start = 1'b0;
        m_key_mode = 1'b0;
        m_key_slot0 = 1'b0;
        m_key_slot1 = 1'b0;
        m_key_esc = 1'b0;
        m_key_up = 1'b0;
        m_key_dn = 1'b0;
        m_key_lt = 1'b0;
        m_key_rt = 1'b0;
        s1_key_up = 1'b0;
        s1_key_dn = 1'b0;
        s1_key_lt = 1'b0;
        s1_key_rt = 1'b0;
        s1_key_rot = 1'b0;
        s1_key_sel1 = 1'b0;
        s1_key_sel2 = 1'b0;
        s1_key_sel3 = 1'b0;
        s1_key_tab = 1'b0;
        s1_key_ok = 1'b0;
        s2_key_up = 1'b0;
        s2_key_dn = 1'b0;
        s2_key_lt = 1'b0;
        s2_key_rt = 1'b0;
        s2_key_rot = 1'b0;
        s2_key_sel1 = 1'b0;
        s2_key_sel2 = 1'b0;
        s2_key_sel3 = 1'b0;
        s2_key_tab = 1'b0;
        s2_key_ok = 1'b0;

        repeat (20) @(posedge clk_m);
        rst_n = 1'b1;

        // T1: automatic link bring-up and MENU mode toggle
        $display("[T1] Waiting for automatic 3-board link bring-up...");
        guard = 0;
        while (!(m_p1_link_ok && m_p2_link_ok && s1_link_ok && s2_link_ok && s1_sync_rx_seen && s2_sync_rx_seen) &&
               guard < 1_000_000) begin
            @(posedge clk_m);
            guard++;
        end
        if (!(m_p1_link_ok && m_p2_link_ok && s1_link_ok && s2_link_ok)) begin
            $error("T1: Link bring-up failed! m1=%b m2=%b s1=%b s2=%b", m_p1_link_ok, m_p2_link_ok, s1_link_ok, s2_link_ok);
            err_cnt++;
        end
        wait_all_settled("T1 bring-up");
        check_3board_consistency("T1 MENU init", 1);

        // toggle timed -> unlimited -> timed and verify both slaves track it
        pulse_m_mode();
        wait_all_settled("T1 mode unlimited");
        if (m_round_limit_en !== 1'b0 || s1_round_limit_en !== 1'b0 || s2_round_limit_en !== 1'b0) begin
            $error("T1: Mode toggle to Unlimited failed");
            err_cnt++;
        end
        pulse_m_mode();
        wait_all_settled("T1 mode timed");
        check_3board_consistency("T1 MENU timed", 1);
        $display("[T1] PASS");

        // T2: placement via PS/2 key pulses (validation and ready toggle)
        $display("[T2] Starting Timed match -> PLACEMENT via PS/2 keys...");
        pulse_m_start();
        wait_all_settled("T2 enter PLACEMENT");
        if (m_screen !== SCR_PLACEMENT || s1_screen !== SCR_PLACEMENT || s2_screen !== SCR_PLACEMENT) begin
            $error("T2: Failed entering PLACEMENT! m=%0d s1=%0d s2=%0d", m_screen, s1_screen, s2_screen);
            err_cnt++;
        end

        // P1: BB starts at (1,1,E); move to (0,0,E) then test invalid out-of-bounds left
        pulse_s1_key("sel1");
        pulse_s1_key("lt"); // (0,1,E)
        pulse_s1_key("up"); // (0,0,E)
        i = s1_plc_err_cnt;
        pulse_s1_key("lt"); // invalid out-of-bounds
        if (s1_plc_err_cnt != i + 1 || ship_c(s1_own_ships_flat[11:0]) !== 4'd0) begin
            $error("T2: S1 out-of-bounds placement was not rejected!");
            err_cnt++;
        end

        // P1: select CR via tab, rotate clockwise to (1,3,S), then try overlapping BB
        pulse_s1_key("tab"); // selects CR (1)
        if (s1_sel_ship !== SHIP_CR) begin
            $error("T2: S1 tab did not select CR");
            err_cnt++;
        end
        pulse_s1_key("rot"); // CR -> (1,3,S) occupying (1,3),(1,4)
        pulse_s1_key("up"); // CR -> (1,2,S)
        pulse_s1_key("up"); // CR -> (1,1,S)
        i = s1_plc_err_cnt;
        pulse_s1_key("up"); // CR -> (1,0,S) overlaps BB (1,0), should be rejected
        if (s1_plc_err_cnt != i + 1 || ship_r(s1_own_ships_flat[23:12]) !== 3'd1) begin
            $error("T2: S1 overlapping placement was not rejected!");
            err_cnt++;
        end
        wait_all_settled("T2 P1 placement moves");
        check_3board_consistency("T2 P1 mid-placement", 1);

        // P1 toggles ready 0 -> 1 -> 0 -> 1
        pulse_s1_key("ok"); // ready=1
        wait_all_settled("T2 P1 ready 1");
        if (m_p1_ready !== 1'b1 || s1_local_ready !== 1'b1) begin
            $error("T2: P1 ready=1 failed");
            err_cnt++;
        end
        pulse_s1_key("ok"); // un-ready=0
        wait_all_settled("T2 P1 ready 0");
        if (m_p1_ready !== 1'b0 || s1_local_ready !== 1'b0) begin
            $error("T2: P1 un-ready failed");
            err_cnt++;
        end
        pulse_s1_key("ok"); // ready=1 again
        wait_all_settled("T2 P1 ready final");

        // P2: move PB right to (9,5,E), then press ready to enter BATTLE
        pulse_s2_key("sel3");
        pulse_s2_key("rt");
        pulse_s2_key("ok");
        wait_all_settled("T2 enter BATTLE");

        if (m_screen !== SCR_BATTLE || m_turn !== TURN_P1 || m_rounds_left !== 4'd15) begin
            $error("T2: Failed transitioning to BATTLE! scr=%0d trn=%0d rnd=%0d", m_screen, m_turn, m_rounds_left);
            err_cnt++;
        end
        check_3board_consistency("T2 post-placement BATTLE", 1);
        $display("[T2] PASS (P1 BB=(0,0,E), CR=(1,1,S), PB=(1,5,E); P2 BB=(8,1,E), CR=(8,3,E), PB=(9,5,E))");

        // T3: shove across all 3 boards, marker preservation, banner, and shifted hit
        $display("[T3] Testing Shove across all 3 boards...");
        // fire 2 misses first so master naturally charges slot0 and both halves have markers
        s1_aim_and_fire(4'd13, 3'd7, "T3 move1 P1 miss");
        s2_aim_and_fire(4'd6, 3'd7, "T3 move2 P2 miss");
        if (m_slot0 < SKILL_SHOVE || m_slot0 > SKILL_SONAR || m_rounds_left !== 4'd14) begin
            $error("T3: Card did not charge on move 2! slot0=%0d rnd=%0d", m_slot0, m_rounds_left);
            err_cnt++;
        end
        check_3board_consistency("T3 pre-shove", 1);

        // load SHOVE into slot0 and cast it
        pre_ships = m_ships_flat;
        pre_s1_marks = s1_shot_marks;
        pre_s2_marks = s2_shot_marks;
        prev_s1_ban = s1_banner_cnt;
        prev_s2_ban = s2_banner_cnt;
        prev_en_tx1 = m_p1_enemy_ship_tx;
        prev_en_tx2 = m_p2_enemy_ship_tx;

        u_master.u_state.slot0 = SKILL_SHOVE;
        pulse_m_slot(1'b0);
        wait_all_settled("T3 post-shove");

        // verify shove moved 1 ship per player, no enemy SHIP_SYNC leaked, markers kept, banners fired
        if (m_p1_enemy_ship_tx != prev_en_tx1 || m_p2_enemy_ship_tx != prev_en_tx2) begin
            $error("T3: Shove leaked enemy SHIP_SYNC! tx1=%0d tx2=%0d", m_p1_enemy_ship_tx - prev_en_tx1, m_p2_enemy_ship_tx - prev_en_tx2);
            err_cnt++;
        end
        if (s1_shot_marks !== pre_s1_marks || s2_shot_marks !== pre_s2_marks) begin
            $error("T3: Shove altered existing shot markers!");
            err_cnt++;
        end
        if (s1_banner_cnt != prev_s1_ban + 1 || !s1_banner_active || s1_banner_skill !== LAST_SHOVE ||
            s2_banner_cnt != prev_s2_ban + 1 || !s2_banner_active || s2_banner_skill !== LAST_SHOVE) begin
            $error("T3: SHOVE banner failed! s1=(cnt:%0d act:%b sk:%0d) s2=(cnt:%0d act:%b sk:%0d)",
                   s1_banner_cnt - prev_s1_ban, s1_banner_active, s1_banner_skill,
                   s2_banner_cnt - prev_s2_ban, s2_banner_active, s2_banner_skill);
            err_cnt++;
        end

        // find which P2 ship moved and verify P1 can hit its shifted bow tile
        moved_idx = -1;
        for (i = 0; i < 3; i++) begin
            if (m_ships_flat[(i + 3) * 12 +: 12] !== pre_ships[(i + 3) * 12 +: 12]) begin
                moved_idx = i;
                moved_col = ship_c(m_ships_flat[(i + 3) * 12 +: 12]);
                moved_row = ship_r(m_ships_flat[(i + 3) * 12 +: 12]);
                moved_dir = ship_d(m_ships_flat[(i + 3) * 12 +: 12]);
            end
        end
        if (moved_idx == -1) begin
            $error("T3: No P2 ship moved during Shove!");
            err_cnt++;
        end
        check_3board_consistency("T3 post-shove", 1);

        // P1 fires at P2's shifted ship bow -> should score HIT
        pre_hp = m_p2_hp;
        s1_aim_and_fire(moved_col, moved_row, "T3 P1 hit shifted P2 ship");
        if (m_p2_hp !== (pre_hp - 3'd1) || get_mark(s1_shot_marks, moved_col, moved_row) !== MARK_HIT) begin
            $error("T3: P1 failed hitting shifted P2 ship at (%0d,%0d)! hp=%0d mark=%0d",
                   moved_col, moved_row, m_p2_hp, get_mark(s1_shot_marks, moved_col, moved_row));
            err_cnt++;
        end
        // P2 re-fires at already-missed tile (6,7) -> allowed and advances turn
        s2_aim_and_fire(4'd6, 3'd7, "T3 P2 re-fire old miss");
        if (m_turn !== TURN_P1 || m_rounds_left !== 4'd13) begin
            $error("T3: P2 re-fire at old miss failed! turn=%0d rnd=%0d", m_turn, m_rounds_left);
            err_cnt++;
        end
        check_3board_consistency("T3 post-shifted-hit", 1);
        $display("[T3] PASS (Shoved P2 ship %0d to (%0d,%0d), old markers kept, SHOVE! banner ok, shifted hit ok)", moved_idx, moved_col, moved_row);

        // T4: recovery (and re-fire healed tile), freeze (double turn), sonar (2-move TTL)
        $display("[T4] Testing Recovery, Freeze, and Sonar across all 3 boards...");
        // recovery: P2's moved_idx ship has 1 hit at segment 0 (moved_col, moved_row)
        prev_s1_ban = s1_banner_cnt;
        prev_s2_ban = s2_banner_cnt;
        u_master.u_state.slot0 = SKILL_RECOVERY;
        pulse_m_slot(1'b0);
        wait_all_settled("T4 recovery");
        if (m_p2_hp !== 3'd7 || s2_banner_skill !== LAST_RECOVERY || s1_banner_skill !== LAST_RECOVERY) begin
            $error("T4: Recovery failed! p2_hp=%0d s1_sk=%0d s2_sk=%0d", m_p2_hp, s1_banner_skill, s2_banner_skill);
            err_cnt++;
        end
        check_3board_consistency("T4 post-recovery", 1);

        // re-fire on the healed tile (moved_col, moved_row) -> should hit again
        s1_aim_and_fire(moved_col, moved_row, "T4 P1 re-fire healed segment");
        if (m_p2_hp !== 3'd6) begin
            $error("T4: Re-firing healed tile did not score fresh hit! p2_hp=%0d", m_p2_hp);
            err_cnt++;
        end
        check_3board_consistency("T4 post-healed-refire", 1);

        // freeze: Player 3 steers tactical cursor onto P2 half (col=10) then casts SKILL_FREEZE
        while (m_aim_col < 4'd10) pulse_m_aim("rt");
        if (!m_aim_active || m_aim_col !== 4'd10) begin
            $error("T4: Player 3 tactical cursor move failed! act=%b col=%0d", m_aim_active, m_aim_col);
            err_cnt++;
        end
        u_master.u_state.slot0 = SKILL_FREEZE;
        pulse_m_slot(1'b0);
        wait_all_settled("T4 freeze cast");
        if (m_freeze_p2 !== 1'b1 || m_freeze_p1 !== 1'b0 || s1_banner_skill !== LAST_FREEZE || s2_banner_skill !== LAST_FREEZE) begin
            $error("T4: Targeted Freeze P2 cast failed! f1=%b f2=%b", m_freeze_p1, m_freeze_p2);
            err_cnt++;
        end
        check_3board_consistency("T4 post-freeze-cast", 1);

        // resolve pending freeze (whichever player is not frozen gets 2 consecutive turns)
        if (m_freeze_p1) begin
            // P2 fires -> P1 skipped -> still TURN_P2
            s2_aim_and_fire(4'd6, 3'd6, "T4 P2 shot 1 (P1 frozen)");
            if (m_turn !== TURN_P2 || m_freeze_p1 !== 1'b0) begin
                $error("T4: Freeze P1 did not grant P2 double turn! turn=%0d f1=%b", m_turn, m_freeze_p1);
                err_cnt++;
            end
            // P2 fires 2nd consecutive shot -> returns to TURN_P1
            s2_aim_and_fire(4'd6, 3'd5, "T4 P2 shot 2 (double turn)");
            if (m_turn !== TURN_P1) begin
                $error("T4: Turn did not return to P1 after double turn! turn=%0d", m_turn);
                err_cnt++;
            end
        end else begin
            // P2 fires -> TURN_P1, then P1 gets 2 consecutive shots before returning to TURN_P2
            s2_aim_and_fire(4'd6, 3'd6, "T4 P2 normal shot before P2 freeze");
            s1_aim_and_fire(4'd13, 3'd6, "T4 P1 shot 1 (P2 frozen)");
            if (m_turn !== TURN_P1 || m_freeze_p2 !== 1'b0) begin
                $error("T4: Freeze P2 did not grant P1 double turn! turn=%0d f2=%b", m_turn, m_freeze_p2);
                err_cnt++;
            end
            s1_aim_and_fire(4'd13, 3'd5, "T4 P1 shot 2 (double turn)");
            if (m_turn !== TURN_P2) begin
                $error("T4: Turn did not return to P2 after double turn! turn=%0d", m_turn);
                err_cnt++;
            end
        end
        check_3board_consistency("T4 post-freeze-double-turn", 1);

        // sonar: cast SKILL_SONAR -> private 2x2 boxes, TTL 2 -> 1 -> 0 auto-hide
        u_master.u_state.slot0 = SKILL_SONAR;
        pulse_m_slot(1'b0);
        wait_all_settled("T4 sonar cast");
        if (m_sonar_ttl !== 2'd2 || !s1_sonar_valid || !s2_sonar_valid ||
            s1_sonar_col < SONAR_P1_COL_MIN || s1_sonar_col > SONAR_P1_COL_MAX ||
            s2_sonar_col > SONAR_P2_COL_MAX || s1_banner_skill !== LAST_SONAR) begin
            $error("T4: Sonar cast failed! ttl=%0d s1=(%b,%0d,%0d) s2=(%b,%0d,%0d)",
                   m_sonar_ttl, s1_sonar_valid, s1_sonar_col, s1_sonar_row,
                   s2_sonar_valid, s2_sonar_col, s2_sonar_row);
            err_cnt++;
        end
        check_3board_consistency("T4 post-sonar ttl=2", 1);

        // 1st move after sonar -> ttl=1, still visible
        if (m_turn == TURN_P1) begin
            s1_aim_and_fire(4'd13, 3'd4, "T4 sonar move 1");
        end else begin
            s2_aim_and_fire(4'd6, 3'd4, "T4 sonar move 1");
        end
        if (m_sonar_ttl !== 2'd1 || !s1_sonar_valid || !s2_sonar_valid) begin
            $error("T4: Sonar expired too early! ttl=%0d s1=%b s2=%b", m_sonar_ttl, s1_sonar_valid, s2_sonar_valid);
            err_cnt++;
        end
        check_3board_consistency("T4 post-sonar ttl=1", 1);

        // 2nd move after sonar -> ttl=0, auto-hidden on both slaves
        if (m_turn == TURN_P1) begin
            s1_aim_and_fire(4'd13, 3'd3, "T4 sonar move 2");
        end else begin
            s2_aim_and_fire(4'd6, 3'd3, "T4 sonar move 2");
        end
        if (m_sonar_ttl !== 2'd0 || s1_sonar_valid || s2_sonar_valid) begin
            $error("T4: Sonar did not auto-hide at ttl=0! ttl=%0d s1=%b s2=%b", m_sonar_ttl, s1_sonar_valid, s2_sonar_valid);
            err_cnt++;
        end
        check_3board_consistency("T4 post-sonar ttl=0", 1);
        $display("[T4] PASS");

        // T5: cable-disconnect fault injection and automatic RESYNC_REQ recovery
        $display("[T5] Injecting Link 1 cable disconnect & testing auto RESYNC_REQ...");
        // align to P2's turn so P2 can shoot P1 while P1 is disconnected
        if (m_turn == TURN_P1) begin
            s1_aim_and_fire(4'd13, 3'd2, "T5 align to P2 turn");
        end

        // cut link 1 completely
        cut_s1_to_m = 1'b1;
        cut_m_to_s1 = 1'b1;
        #11_000_000; // 11 ms > 10 ms SIM_LINK_TO

        if (m_p1_link_ok !== 1'b0 || s1_link_ok !== 1'b0) begin
            $error("T5: Link 1 did not drop! m_p1=%b s1=%b", m_p1_link_ok, s1_link_ok);
            err_cnt++;
        end

        // verify slave P1 freezes local inputs while link_ok == 0
        saved_aim_c = s1_aim_col;
        saved_aim_r = s1_aim_row;
        pulse_s1_key("up");
        pulse_s1_key("lt");
        pulse_s1_key("ok");
        if (s1_aim_col !== saved_aim_c || s1_aim_row !== saved_aim_r || s1_fire_pending) begin
            $error("T5: Slave P1 accepted inputs while link_ok==0! aim=(%0d,%0d) fire_pend=%b",
                   s1_aim_col, s1_aim_row, s1_fire_pending);
            err_cnt++;
        end

        // diverge master state while P1 is disconnected:
        // P2 hits P1's BB bow and master casts SONAR
        s2_aim_and_fire(ship_c(m_ships_flat[11:0]), ship_r(m_ships_flat[11:0]), "T5 P2 hits P1 while disconnected");
        u_master.u_state.slot0 = SKILL_SONAR;
        pulse_m_slot(1'b0);
        wait_all_settled("T5 Master diverged while P1 down");

        // confirm P1 is stale right before reconnect
        if (s1_p1_hp === m_p1_hp || s1_sonar_valid === 1'b1) begin
            $error("T5: Expected S1 view to be stale before reconnect!");
            err_cnt++;
        end

        // reconnect link 1 and verify automatic RESYNC_REQ restores lockstep
        prev_resync = s1_resync_tx_cnt;
        cut_s1_to_m = 1'b0;
        cut_m_to_s1 = 1'b0;

        guard = 0;
        while (!(m_p1_link_ok && s1_link_ok && (s1_resync_tx_cnt > prev_resync)) && guard < 1_000_000) begin
            @(posedge clk_m);
            guard++;
        end
        if (!(m_p1_link_ok && s1_link_ok && (s1_resync_tx_cnt > prev_resync))) begin
            $error("T5: Auto RESYNC_REQ did not fire on reconnect! m1=%b s1=%b resync_cnt=%0d",
                   m_p1_link_ok, s1_link_ok, s1_resync_tx_cnt - prev_resync);
            err_cnt++;
        end
        wait_all_settled("T5 post-resync burst");

        // RESYNC_REQ now restores all 8 rows of shot_marks via OP_MARKS_SYNC,
        // so full 3-board consistency including shot_marks (check_marks=1) must hold
        if (s1_resync_busy !== 1'b0) begin
            $error("T5: s1_resync_busy stayed asserted after resync burst completed!");
            err_cnt++;
        end
        check_3board_consistency("T5 post-resync lockstep", 1);
        $display("[T5] PASS (Link 1 dropped, inputs frozen, state diverged, auto RESYNC_REQ restored exact lockstep)");

        // T6: finish timed (15-round) match to integrity victory and full reveal
        $display("[T6] Playing out remaining rounds of Timed (15-round) match (rounds_left=%0d)...", m_rounds_left);
        guard = 0;
        while ((m_screen == SCR_BATTLE) && guard < 40) begin
            if (m_turn == TURN_P1) begin
                s1_aim_and_fire(4'd13, 3'd0, "T6 timed P1 drain");
            end else begin
                s2_aim_and_fire(4'd6, 3'd0, "T6 timed P2 drain");
            end
            guard++;
        end

        if (m_screen !== SCR_VICTORY || m_rounds_left !== 4'd0) begin
            $error("T6: Timed match did not finish at rounds_left==0! scr=%0d rnd=%0d", m_screen, m_rounds_left);
            err_cnt++;
        end
        // verify Player 3 (Master) wins when timed match is prolonged to rounds_left == 0
        if (m_winner !== WIN_P3 || s1_winner !== WIN_P3 || s2_winner !== WIN_P3) begin
            $error("T6: Timed P3 (Master) winner wrong! m=%0d s1=%0d s2=%0d", m_winner, s1_winner, s2_winner);
            err_cnt++;
        end
        if (s1_enemy_ships_revealed !== 3'b111 || s2_enemy_ships_revealed !== 3'b111) begin
            $error("T6: VICTORY did not reveal all 3 enemy ships! s1=%b s2=%b",
                   s1_enemy_ships_revealed, s2_enemy_ships_revealed);
            err_cnt++;
        end
        check_3board_consistency("T6 timed VICTORY", 1);

        // return to MENU
        pulse_m_start();
        wait_all_settled("T6 return to MENU");
        if (m_screen !== SCR_MENU || s1_enemy_ships_revealed !== 3'b000 || s2_enemy_ships_revealed !== 3'b000 ||
            s1_shot_marks !== 224'd0 || s2_shot_marks !== 224'd0) begin
            $error("T6: Return to MENU cleanup failed!");
            err_cnt++;
        end
        check_3board_consistency("T6 back in MENU", 1);
        $display("[T6] PASS (Timed victory winner=%0d, p1_hp=%0d, p2_hp=%0d, all enemy ships revealed & cleaned)", m_winner, m_p1_hp, m_p2_hp);

        // T7: full unlimited mode match to elimination victory (p2_hp == 0) + Esc reset
        $display("[T7] Starting Unlimited mode elimination match...");
        pulse_m_mode(); // timed -> unlimited
        wait_all_settled("T7 set unlimited");
        pulse_m_start(); // MENU -> PLACEMENT
        wait_all_settled("T7 enter PLACEMENT");

        // both slaves confirm default fleets:
        // P1: BB(1,1,E), CR(1,3,E), PB(1,5,E); P2: BB(8,1,E), CR(8,3,E), PB(8,5,E)
        pulse_s1_key("ok");
        pulse_s2_key("ok");
        wait_all_settled("T7 enter BATTLE");
        if (m_screen !== SCR_BATTLE || m_round_limit_en !== 1'b0 || m_rounds_left !== 4'd0) begin
            $error("T7: Failed starting Unlimited BATTLE! scr=%0d lim=%b rnd=%0d", m_screen, m_round_limit_en, m_rounds_left);
            err_cnt++;
        end
        check_3board_consistency("T7 Unlimited start", 1);

        // sink P2 PB: (8,5), (9,5)
        s1_aim_and_fire(4'd8, 3'd5, "T7 P1 hit PB0");
        s2_aim_and_fire(4'd0, 3'd0, "T7 P2 miss 1");
        s1_aim_and_fire(4'd9, 3'd5, "T7 P1 sink PB1");
        if (s1_enemy_ships_revealed !== 3'b100 || m_p2_hp !== 3'd5) begin
            $error("T7: Sinking P2 PB did not reveal ONLY PB! rev=%b p2_hp=%0d", s1_enemy_ships_revealed, m_p2_hp);
            err_cnt++;
        end
        check_3board_consistency("T7 after PB sunk", 1);
        s2_aim_and_fire(4'd0, 3'd1, "T7 P2 miss 2");

        // sink P2 CR: (8,3), (9,3)
        s1_aim_and_fire(4'd8, 3'd3, "T7 P1 hit CR0");
        s2_aim_and_fire(4'd0, 3'd2, "T7 P2 miss 3");
        s1_aim_and_fire(4'd9, 3'd3, "T7 P1 sink CR1");
        if (s1_enemy_ships_revealed !== 3'b110 || m_p2_hp !== 3'd3) begin
            $error("T7: Sinking P2 CR did not reveal PB+CR! rev=%b p2_hp=%0d", s1_enemy_ships_revealed, m_p2_hp);
            err_cnt++;
        end
        check_3board_consistency("T7 after CR sunk", 1);
        s2_aim_and_fire(4'd0, 3'd3, "T7 P2 miss 4");

        // sink P2 BB: (8,1), (9,1), (10,1) -> P1 wins by elimination
        s1_aim_and_fire(4'd8, 3'd1, "T7 P1 hit BB0");
        s2_aim_and_fire(4'd0, 3'd4, "T7 P2 miss 5");
        s1_aim_and_fire(4'd9, 3'd1, "T7 P1 hit BB1");
        s2_aim_and_fire(4'd0, 3'd5, "T7 P2 miss 6");
        s1_aim_and_fire(4'd10, 3'd1, "T7 P1 sink BB2 -> VICTORY");

        if (m_screen !== SCR_VICTORY || m_winner !== WIN_P1 || m_p2_hp !== 3'd0 ||
            s1_enemy_ships_revealed !== 3'b111 || s2_enemy_ships_revealed !== 3'b111) begin
            $error("T7: Unlimited elimination victory failed! scr=%0d win=%0d p2_hp=%0d rev1=%b rev2=%b",
                   m_screen, m_winner, m_p2_hp, s1_enemy_ships_revealed, s2_enemy_ships_revealed);
            err_cnt++;
        end
        check_3board_consistency("T7 Unlimited VICTORY", 1);

        // Esc soft-reset back to MENU
        pulse_m_esc();
        wait_all_settled("T7 Esc soft-reset");
        if (m_screen !== SCR_MENU) begin
            $error("T7: Esc soft-reset did not return to MENU!");
            err_cnt++;
        end
        check_3board_consistency("T7 post-Esc MENU", 1);
        $display("[T7] PASS");

        // T8: transient TX-only drop exhausting MAX_RETRIES while link_ok=1 must NOT lock FIRE_WAIT_RES
        $display("[T8] Testing transient OP_ACT_FIRE retry-exhaustion recovery (no FIRE_WAIT_RES lock)...");
        pulse_m_start(); // MENU -> PLACEMENT
        wait_all_settled("T8 enter PLACEMENT");
        pulse_s1_key("ok");
        pulse_s2_key("ok");
        wait_all_settled("T8 enter BATTLE");

        // cut only S1->M so Master heartbeats keep s1_link_ok==1, then fire from S1
        cut_s1_to_m = 1'b1;
        pulse_s1_key("ok");
        // 1 initial tx + 3 retries = 4 * (~0.85 ms wire + 2.5 ms SIM_ACK_TO) ~= 13.3 ms (< 15 ms guard)
        guard = 0;
        while (s1_fire_pending && guard < 1_500_000) begin
            @(posedge clk_m);
            guard++;
        end
        if (s1_fire_pending !== 1'b0 || s1_link_ok !== 1'b1) begin
            $error("T8: Slave P1 stuck in FIRE_WAIT_RES after MAX_RETRIES drop! fire_pend=%b link_ok=%b",
                   s1_fire_pending, s1_link_ok);
            err_cnt++;
        end
        // restore S1->M and confirm auto-resync + subsequent P1 fire succeeds
        cut_s1_to_m = 1'b0;
        wait_all_settled("T8 post-tx-fail resync");
        s1_aim_and_fire(4'd13, 3'd7, "T8 P1 fire after recovery");
        if (m_turn !== TURN_P2) begin
            $error("T8: P1 failed firing after TX-fail recovery! turn=%0d", m_turn);
            err_cnt++;
        end
        check_3board_consistency("T8 post-recovery", 1);
        $display("[T8] PASS");

        if (err_cnt == 0) begin
            $display("PASS: tb_game_3board (all 8 end-to-end 3-board UART tests passed with 0 errors)");
        end else begin
            $fatal(1, "FAIL: tb_game_3board (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule
