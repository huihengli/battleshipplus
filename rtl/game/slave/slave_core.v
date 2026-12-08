`timescale 1ns / 1ps

// module: slave_core
// purpose: top-level wrapper for Board 1 (Slave P1, IS_P2=0) and Board 2 (Slave P2, IS_P2=1)
//          Layer-3 game logic. integrates slave_bridge, slave_view, and slave_game_fsm;
//          exposes clean interfaces to link_ctrl, PS/2 key pulses, and private VGA renderer.

module slave_core #(
    parameter [0:0]   IS_P2         = 1'b0,
    parameter integer KA_PERIOD     = 20_000_000,  // 200 ms keepalive at 100 MHz
    parameter integer BANNER_CYCLES = 300_000_000  // 3.0 s event banner hold at 100 MHz
)(
    input  wire         clk,
    input  wire         rst_n,

    // Slave PS/2 1-cycle key-press pulses
    input  wire         key_up,
    input  wire         key_dn,
    input  wire         key_lt,
    input  wire         key_rt,
    input  wire         key_rot,
    input  wire         key_sel1,
    input  wire         key_sel2,
    input  wire         key_sel3,
    input  wire         key_tab,
    input  wire         key_ok,

    // Layer-2 link_ctrl interface
    output wire         link_tx_req,
    output wire [7:0]   link_tx_op,
    output wire [39:0]  link_tx_pay,
    input  wire         link_tx_busy,
    input  wire         link_rx_valid,
    input  wire [7:0]   link_rx_op,
    input  wire [39:0]  link_rx_pay,
    input  wire         link_ok,

    // Read-only Private View Bus (for VGA renderer & debug)
    output wire [35:0]  own_ships_flat,
    output wire [2:0]   own_ships_alive,
    output wire [35:0]  enemy_ships_flat,
    output wire [2:0]   enemy_ships_alive,
    output wire [2:0]   enemy_ships_revealed,
    output wire [223:0] shot_marks,

    output wire [1:0]   sel_ship,
    output wire         local_ready,
    output wire [3:0]   aim_col,
    output wire [2:0]   aim_row,
    output wire         fire_pending,
    output wire         place_err_pulse,

    output wire [1:0]   screen,
    output wire [1:0]   turn,
    output wire [1:0]   winner,
    output wire         round_limit_en,
    output wire [3:0]   rounds_left,
    output wire         p1_ready,
    output wire         p2_ready,
    output wire         freeze_p1,
    output wire         freeze_p2,
    output wire [2:0]   p1_hp,
    output wire [2:0]   p2_hp,
    output wire [2:0]   slot0,
    output wire [2:0]   slot1,
    output wire         charge_move_cnt,
    output wire [1:0]   last_skill,
    output wire [3:0]   last_skill_seq,
    output wire         sync_rx_seen,

    output wire         sonar_valid,
    output wire [1:0]   sonar_ttl,
    output wire [3:0]   sonar_col,
    output wire [2:0]   sonar_row,
    output wire         sonar_det,

    output wire         banner_pulse,
    output wire         banner_active,
    output wire [1:0]   banner_skill
);

    // Internal bridge <-> view / fsm wires
    wire        tx_push;
    wire [7:0]  tx_op;
    wire [39:0] tx_pay;
    wire        tx_full;
    wire        tx_empty_unused;

    wire        rx_sync_valid;
    wire [1:0]  rx_screen, rx_turn, rx_winner;
    wire        rx_freeze_p1, rx_freeze_p2;
    wire [3:0]  rx_rounds_left;
    wire        rx_round_lim_en, rx_p1_ready, rx_p2_ready, rx_charge_cnt;
    wire [1:0]  rx_sonar_ttl;
    wire [2:0]  rx_p1_hp, rx_p2_hp;
    wire [2:0]  rx_slot0, rx_slot1;
    wire [1:0]  rx_last_skill;
    wire [3:0]  rx_last_seq;

    wire        rx_shot_valid;
    wire        rx_shot_shooter_p2;
    wire [3:0]  rx_shot_col;
    wire [2:0]  rx_shot_row;
    wire [1:0]  rx_shot_res;
    wire [1:0]  rx_shot_hit_idx_unused;
    wire [1:0]  rx_shot_new_hp_unused;

    wire        rx_ship_valid;
    wire [1:0]  rx_ship_idx;
    wire        rx_ship_is_enemy;
    wire [1:0]  rx_ship_dir;
    wire [2:0]  rx_ship_hmask;
    wire        rx_ship_alive;
    wire [3:0]  rx_ship_col;
    wire [2:0]  rx_ship_row;

    wire        rx_sonar_valid;
    wire        rx_sonar_en;
    wire [3:0]  rx_sonar_col;
    wire [2:0]  rx_sonar_row;
    wire        rx_sonar_det;

    wire        local_ship_we;
    wire [1:0]  local_ship_widx;
    wire [3:0]  local_ship_wcol;
    wire [2:0]  local_ship_wrow;
    wire [1:0]  local_ship_wdir;

    wire [5:0]  own_ships_hp_flat_unused;
    wire [62:0] own_ships_seg_flat;

    wire        last_shot_valid_unused;
    wire        last_shot_shooter_p2_unused;
    wire [3:0]  last_shot_col_unused;
    wire [2:0]  last_shot_row_unused;
    wire [1:0]  last_shot_res_unused;

    slave_bridge #(
        .KA_PERIOD(KA_PERIOD)
    ) u_bridge (
        .clk                (clk),
        .rst_n              (rst_n),
        .link_ok            (link_ok),
        .tx_push            (tx_push),
        .tx_op              (tx_op),
        .tx_pay             (tx_pay),
        .tx_full            (tx_full),
        .tx_empty           (tx_empty_unused),
        .link_tx_req        (link_tx_req),
        .link_tx_op         (link_tx_op),
        .link_tx_pay        (link_tx_pay),
        .link_tx_busy       (link_tx_busy),
        .link_rx_valid      (link_rx_valid),
        .link_rx_op         (link_rx_op),
        .link_rx_pay        (link_rx_pay),
        .rx_sync_valid      (rx_sync_valid),
        .rx_screen          (rx_screen),
        .rx_turn            (rx_turn),
        .rx_winner          (rx_winner),
        .rx_freeze_p1       (rx_freeze_p1),
        .rx_freeze_p2       (rx_freeze_p2),
        .rx_rounds_left     (rx_rounds_left),
        .rx_round_lim_en    (rx_round_lim_en),
        .rx_p1_ready        (rx_p1_ready),
        .rx_p2_ready        (rx_p2_ready),
        .rx_charge_cnt      (rx_charge_cnt),
        .rx_sonar_ttl       (rx_sonar_ttl),
        .rx_p1_hp           (rx_p1_hp),
        .rx_p2_hp           (rx_p2_hp),
        .rx_slot0           (rx_slot0),
        .rx_slot1           (rx_slot1),
        .rx_last_skill      (rx_last_skill),
        .rx_last_seq        (rx_last_seq),
        .rx_shot_valid      (rx_shot_valid),
        .rx_shot_shooter_p2 (rx_shot_shooter_p2),
        .rx_shot_col        (rx_shot_col),
        .rx_shot_row        (rx_shot_row),
        .rx_shot_res        (rx_shot_res),
        .rx_shot_hit_idx    (rx_shot_hit_idx_unused),
        .rx_shot_new_hp     (rx_shot_new_hp_unused),
        .rx_ship_valid      (rx_ship_valid),
        .rx_ship_idx        (rx_ship_idx),
        .rx_ship_is_enemy   (rx_ship_is_enemy),
        .rx_ship_dir        (rx_ship_dir),
        .rx_ship_hmask      (rx_ship_hmask),
        .rx_ship_alive      (rx_ship_alive),
        .rx_ship_col        (rx_ship_col),
        .rx_ship_row        (rx_ship_row),
        .rx_sonar_valid     (rx_sonar_valid),
        .rx_sonar_en        (rx_sonar_en),
        .rx_sonar_col       (rx_sonar_col),
        .rx_sonar_row       (rx_sonar_row),
        .rx_sonar_det       (rx_sonar_det)
    );

    slave_view #(
        .IS_P2        (IS_P2),
        .BANNER_CYCLES(BANNER_CYCLES)
    ) u_view (
        .clk                  (clk),
        .rst_n                (rst_n),
        .local_ship_we        (local_ship_we),
        .local_ship_widx      (local_ship_widx),
        .local_ship_wcol      (local_ship_wcol),
        .local_ship_wrow      (local_ship_wrow),
        .local_ship_wdir      (local_ship_wdir),
        .rx_sync_valid        (rx_sync_valid),
        .rx_screen            (rx_screen),
        .rx_turn              (rx_turn),
        .rx_winner            (rx_winner),
        .rx_freeze_p1         (rx_freeze_p1),
        .rx_freeze_p2         (rx_freeze_p2),
        .rx_rounds_left       (rx_rounds_left),
        .rx_round_lim_en      (rx_round_lim_en),
        .rx_p1_ready          (rx_p1_ready),
        .rx_p2_ready          (rx_p2_ready),
        .rx_charge_cnt        (rx_charge_cnt),
        .rx_sonar_ttl         (rx_sonar_ttl),
        .rx_p1_hp             (rx_p1_hp),
        .rx_p2_hp             (rx_p2_hp),
        .rx_slot0             (rx_slot0),
        .rx_slot1             (rx_slot1),
        .rx_last_skill        (rx_last_skill),
        .rx_last_seq          (rx_last_seq),
        .rx_shot_valid        (rx_shot_valid),
        .rx_shot_shooter_p2   (rx_shot_shooter_p2),
        .rx_shot_col          (rx_shot_col),
        .rx_shot_row          (rx_shot_row),
        .rx_shot_res          (rx_shot_res),
        .rx_ship_valid        (rx_ship_valid),
        .rx_ship_idx          (rx_ship_idx),
        .rx_ship_is_enemy     (rx_ship_is_enemy),
        .rx_ship_dir          (rx_ship_dir),
        .rx_ship_hmask        (rx_ship_hmask),
        .rx_ship_alive        (rx_ship_alive),
        .rx_ship_col          (rx_ship_col),
        .rx_ship_row          (rx_ship_row),
        .rx_sonar_valid       (rx_sonar_valid),
        .rx_sonar_en          (rx_sonar_en),
        .rx_sonar_col         (rx_sonar_col),
        .rx_sonar_row         (rx_sonar_row),
        .rx_sonar_det         (rx_sonar_det),
        .own_ships_flat       (own_ships_flat),
        .own_ships_alive      (own_ships_alive),
        .own_ships_hp_flat    (own_ships_hp_flat_unused),
        .own_ships_seg_flat   (own_ships_seg_flat),
        .enemy_ships_flat     (enemy_ships_flat),
        .enemy_ships_alive    (enemy_ships_alive),
        .enemy_ships_revealed (enemy_ships_revealed),
        .shot_marks           (shot_marks),
        .last_shot_valid      (last_shot_valid_unused),
        .last_shot_shooter_p2 (last_shot_shooter_p2_unused),
        .last_shot_col        (last_shot_col_unused),
        .last_shot_row        (last_shot_row_unused),
        .last_shot_res        (last_shot_res_unused),
        .screen               (screen),
        .turn                 (turn),
        .winner               (winner),
        .round_limit_en       (round_limit_en),
        .rounds_left          (rounds_left),
        .p1_ready             (p1_ready),
        .p2_ready             (p2_ready),
        .freeze_p1            (freeze_p1),
        .freeze_p2            (freeze_p2),
        .p1_hp                (p1_hp),
        .p2_hp                (p2_hp),
        .slot0                (slot0),
        .slot1                (slot1),
        .charge_move_cnt      (charge_move_cnt),
        .last_skill           (last_skill),
        .last_skill_seq       (last_skill_seq),
        .sync_rx_seen         (sync_rx_seen),
        .sonar_valid          (sonar_valid),
        .sonar_ttl            (sonar_ttl),
        .sonar_col            (sonar_col),
        .sonar_row            (sonar_row),
        .sonar_det            (sonar_det),
        .banner_pulse         (banner_pulse),
        .banner_active        (banner_active),
        .banner_skill         (banner_skill)
    );

    slave_game_fsm #(
        .IS_P2(IS_P2)
    ) u_fsm (
        .clk                (clk),
        .rst_n              (rst_n),
        .link_ok            (link_ok),
        .key_up             (key_up),
        .key_dn             (key_dn),
        .key_lt             (key_lt),
        .key_rt             (key_rt),
        .key_rot            (key_rot),
        .key_sel1           (key_sel1),
        .key_sel2           (key_sel2),
        .key_sel3           (key_sel3),
        .key_tab            (key_tab),
        .key_ok             (key_ok),
        .own_ships_flat     (own_ships_flat),
        .own_ships_seg_flat (own_ships_seg_flat),
        .screen             (screen),
        .turn               (turn),
        .rx_sync_valid      (rx_sync_valid),
        .rx_screen          (rx_screen),
        .rx_turn            (rx_turn),
        .rx_p1_ready        (rx_p1_ready),
        .rx_p2_ready        (rx_p2_ready),
        .rx_shot_valid      (rx_shot_valid),
        .rx_shot_shooter_p2 (rx_shot_shooter_p2),
        .tx_full            (tx_full),
        .tx_push            (tx_push),
        .tx_op              (tx_op),
        .tx_pay             (tx_pay),
        .local_ship_we      (local_ship_we),
        .local_ship_widx    (local_ship_widx),
        .local_ship_wcol    (local_ship_wcol),
        .local_ship_wrow    (local_ship_wrow),
        .local_ship_wdir    (local_ship_wdir),
        .sel_ship           (sel_ship),
        .local_ready        (local_ready),
        .aim_col            (aim_col),
        .aim_row            (aim_row),
        .fire_pending       (fire_pending),
        .place_err_pulse    (place_err_pulse)
    );

endmodule
