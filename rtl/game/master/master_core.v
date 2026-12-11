`timescale 1ns / 1ps

// module: master_core
// purpose: top-level wrapper for Board 3 (Master) Layer-3 game logic.
//          integrates lfsr_prng, master_state, master_skills, master_game_fsm,
//          and master_bridge; exposes clean interfaces to link_ctrl (x2), PS/2, and VGA.

module master_core #(
    parameter integer HB_PERIOD = 10_000_000, // 100 ms SYNC_STATE heartbeat
    parameter [31:0]  PRNG_SEED = 32'hACE1_BEEF
)(
    input  wire         clk,
    input  wire         rst_n,

    // Master PS/2 key-press pulses (1-cycle)
    input  wire         key_start,
    input  wire         key_mode,
    input  wire         key_slot0,
    input  wire         key_slot1,
    input  wire         key_esc,

    // Optional external hardware entropy (e.g. SPI accelerometer X^Y^Z; tie 8'd0 in sim)
    input  wire [7:0]   entropy_ext,

    // Layer-2 link_ctrl port 1 (P1)
    output wire         link_p1_tx_req,
    output wire [7:0]   link_p1_tx_op,
    output wire [39:0]  link_p1_tx_pay,
    input  wire         link_p1_tx_busy,
    input  wire         link_p1_rx_valid,
    input  wire [7:0]   link_p1_rx_op,
    input  wire [39:0]  link_p1_rx_pay,
    input  wire         link_ok_p1,

    // Layer-2 link_ctrl port 2 (P2)
    output wire         link_p2_tx_req,
    output wire [7:0]   link_p2_tx_op,
    output wire [39:0]  link_p2_tx_pay,
    input  wire         link_p2_tx_busy,
    input  wire         link_p2_rx_valid,
    input  wire [7:0]   link_p2_rx_op,
    input  wire [39:0]  link_p2_rx_pay,
    input  wire         link_ok_p2,

    // Read-only Global View Bus (for VGA renderer & debug)
    output wire [71:0]  ships_flat,
    output wire [5:0]   ships_alive,
    output wire [2:0]   p1_hp,
    output wire [2:0]   p2_hp,
    output wire [223:0] shot_marks,
    output wire [1:0]   screen,
    output wire [1:0]   turn,
    output wire [1:0]   winner,
    output wire         round_limit_en,
    output wire [3:0]   rounds_left,
    output wire         p1_ready,
    output wire         p2_ready,
    output wire         freeze_p1,
    output wire         freeze_p2,
    output wire [2:0]   slot0,
    output wire [2:0]   slot1,
    output wire         charge_move_cnt,
    output wire [1:0]   last_skill,
    output wire [3:0]   last_skill_seq,
    output wire [1:0]   sonar_ttl,
    output wire [3:0]   sonar_p1_col,
    output wire [2:0]   sonar_p1_row,
    output wire         sonar_p1_det,
    output wire [3:0]   sonar_p2_col,
    output wire [2:0]   sonar_p2_row,
    output wire         sonar_p2_det
);

    // Internal entropy mixer: mix cycle counter whenever a key or RX packet arrives
    reg [7:0] entropy_cnt;
    always @(posedge clk) begin
        if (!rst_n) entropy_cnt <= 8'd0;
        else        entropy_cnt <= entropy_cnt + 8'd1;
    end

    wire prng_mix_en = key_start | key_mode | key_slot0 | key_slot1 | link_p1_rx_valid | link_p2_rx_valid;

    wire [15:0] rand_val_unused;
    wire [2:0]  rand_card;
    wire        rand_coin;
    wire [1:0]  rand_dir_p1, rand_dir_p2;
    wire [1:0]  rand_ship_p1, rand_ship_p2;
    wire [3:0]  rand_sonar_p1_col, rand_sonar_p2_col;
    wire [2:0]  rand_sonar_p1_row, rand_sonar_p2_row;

    lfsr_prng #(.INIT_SEED(PRNG_SEED)) u_prng (
        .clk               (clk),
        .rst_n             (rst_n),
        .enable            (1'b1),
        .mix_en            (prng_mix_en),
        .mix_data          (entropy_cnt ^ entropy_ext),
        .rand_val          (rand_val_unused),
        .rand_card         (rand_card),
        .rand_coin         (rand_coin),
        .rand_dir_p1       (rand_dir_p1),
        .rand_dir_p2       (rand_dir_p2),
        .rand_ship_p1      (rand_ship_p1),
        .rand_ship_p2      (rand_ship_p2),
        .rand_sonar_p1_col (rand_sonar_p1_col),
        .rand_sonar_p1_row (rand_sonar_p1_row),
        .rand_sonar_p2_col (rand_sonar_p2_col),
        .rand_sonar_p2_row (rand_sonar_p2_row)
    );

    // Internal state / bridge / skill interconnect wires
    wire         clear_board;
    wire         p1_ship_we, p2_ship_we;
    wire [1:0]   p1_ship_widx, p2_ship_widx;
    wire [3:0]   p1_ship_wcol, p2_ship_wcol;
    wire [2:0]   p1_ship_wrow, p2_ship_wrow;
    wire [1:0]   p1_ship_wdir, p2_ship_wdir;
    wire [2:0]   p1_ship_whmask, p2_ship_whmask;
    wire         mark_we;
    wire [3:0]   mark_wcol;
    wire [2:0]   mark_wrow;
    wire [1:0]   mark_wval;
    wire         ctrl_we;
    wire [1:0]   ctrl_screen_in, ctrl_turn_in, ctrl_winner_in;
    wire         ctrl_round_lim_en_in, ctrl_round_half_in;
    wire [3:0]   ctrl_rounds_left_in;
    wire         ctrl_p1_ready_in, ctrl_p2_ready_in;
    wire         ctrl_freeze_p1_in, ctrl_freeze_p2_in;
    wire         skill_we;
    wire [2:0]   skill_slot0_in, skill_slot1_in;
    wire         skill_charge_cnt_in;
    wire [1:0]   skill_last_in;
    wire [3:0]   skill_last_seq_in;
    wire         sonar_we;
    wire [1:0]   sonar_ttl_in;
    wire [3:0]   sonar_p1_col_in, sonar_p2_col_in;
    wire [2:0]   sonar_p1_row_in, sonar_p2_row_in;
    wire         sonar_p1_det_in, sonar_p2_det_in;

    wire [11:0]  ships_hp_flat;
    wire [125:0] ships_seg_flat;
    wire         round_half;
    wire [39:0]  sync_state_pay;

    master_state u_state (
        .clk                 (clk),
        .rst_n               (rst_n),
        .clear_board         (clear_board),
        .p1_ship_we          (p1_ship_we),
        .p1_ship_widx        (p1_ship_widx),
        .p1_ship_wcol        (p1_ship_wcol),
        .p1_ship_wrow        (p1_ship_wrow),
        .p1_ship_wdir        (p1_ship_wdir),
        .p1_ship_whmask      (p1_ship_whmask),
        .p2_ship_we          (p2_ship_we),
        .p2_ship_widx        (p2_ship_widx),
        .p2_ship_wcol        (p2_ship_wcol),
        .p2_ship_wrow        (p2_ship_wrow),
        .p2_ship_wdir        (p2_ship_wdir),
        .p2_ship_whmask      (p2_ship_whmask),
        .mark_we             (mark_we),
        .mark_wcol           (mark_wcol),
        .mark_wrow           (mark_wrow),
        .mark_wval           (mark_wval),
        .ctrl_we             (ctrl_we),
        .ctrl_screen_in      (ctrl_screen_in),
        .ctrl_turn_in        (ctrl_turn_in),
        .ctrl_winner_in      (ctrl_winner_in),
        .ctrl_round_lim_en_in(ctrl_round_lim_en_in),
        .ctrl_rounds_left_in (ctrl_rounds_left_in),
        .ctrl_round_half_in  (ctrl_round_half_in),
        .ctrl_p1_ready_in    (ctrl_p1_ready_in),
        .ctrl_p2_ready_in    (ctrl_p2_ready_in),
        .ctrl_freeze_p1_in   (ctrl_freeze_p1_in),
        .ctrl_freeze_p2_in   (ctrl_freeze_p2_in),
        .skill_we            (skill_we),
        .skill_slot0_in      (skill_slot0_in),
        .skill_slot1_in      (skill_slot1_in),
        .skill_charge_cnt_in (skill_charge_cnt_in),
        .skill_last_in       (skill_last_in),
        .skill_last_seq_in   (skill_last_seq_in),
        .sonar_we            (sonar_we),
        .sonar_ttl_in        (sonar_ttl_in),
        .sonar_p1_col_in     (sonar_p1_col_in),
        .sonar_p1_row_in     (sonar_p1_row_in),
        .sonar_p1_det_in     (sonar_p1_det_in),
        .sonar_p2_col_in     (sonar_p2_col_in),
        .sonar_p2_row_in     (sonar_p2_row_in),
        .sonar_p2_det_in     (sonar_p2_det_in),
        .ships_flat          (ships_flat),
        .ships_alive         (ships_alive),
        .ships_hp_flat       (ships_hp_flat),
        .p1_hp               (p1_hp),
        .p2_hp               (p2_hp),
        .ships_seg_flat      (ships_seg_flat),
        .shot_marks          (shot_marks),
        .screen              (screen),
        .turn                (turn),
        .winner              (winner),
        .round_limit_en      (round_limit_en),
        .rounds_left         (rounds_left),
        .round_half          (round_half),
        .p1_ready            (p1_ready),
        .p2_ready            (p2_ready),
        .freeze_p1           (freeze_p1),
        .freeze_p2           (freeze_p2),
        .slot0               (slot0),
        .slot1               (slot1),
        .charge_move_cnt     (charge_move_cnt),
        .last_skill          (last_skill),
        .last_skill_seq      (last_skill_seq),
        .sonar_ttl           (sonar_ttl),
        .sonar_p1_col        (sonar_p1_col),
        .sonar_p1_row        (sonar_p1_row),
        .sonar_p1_det        (sonar_p1_det),
        .sonar_p2_col        (sonar_p2_col),
        .sonar_p2_row        (sonar_p2_row),
        .sonar_p2_det        (sonar_p2_det),
        .sync_state_pay      (sync_state_pay)
    );

    wire        skill_start;
    wire [2:0]  skill_type;
    wire        skill_busy_unused;
    wire        skill_done;
    wire [2:0]  skill_done_type;
    wire        p1_shove_ok, p2_shove_ok;
    wire [1:0]  p1_shove_idx, p2_shove_idx;
    wire [3:0]  p1_shove_col, p2_shove_col;
    wire [2:0]  p1_shove_row, p2_shove_row;
    wire [1:0]  p1_shove_dir, p2_shove_dir;
    wire [2:0]  p1_shove_hmask, p2_shove_hmask;
    wire        frz_target_p2;
    wire        p1_rec_ok, p2_rec_ok;
    wire [1:0]  p1_rec_idx, p2_rec_idx;
    wire [3:0]  p1_rec_col, p2_rec_col;
    wire [2:0]  p1_rec_row, p2_rec_row;
    wire [1:0]  p1_rec_dir, p2_rec_dir;
    wire [2:0]  p1_rec_new_hmask, p2_rec_new_hmask;
    wire [3:0]  snr_p1_col, snr_p2_col;
    wire [2:0]  snr_p1_row, snr_p2_row;
    wire        snr_p1_det, snr_p2_det;

    master_skills u_skills (
        .clk               (clk),
        .rst_n             (rst_n),
        .start             (skill_start),
        .skill_type        (skill_type),
        .ships_flat        (ships_flat),
        .ships_alive       (ships_alive),
        .ships_seg_flat    (ships_seg_flat),
        .rand_coin         (rand_coin),
        .rand_dir_p1       (rand_dir_p1),
        .rand_dir_p2       (rand_dir_p2),
        .rand_ship_p1      (rand_ship_p1),
        .rand_ship_p2      (rand_ship_p2),
        .rand_sonar_p1_col (rand_sonar_p1_col),
        .rand_sonar_p1_row (rand_sonar_p1_row),
        .rand_sonar_p2_col (rand_sonar_p2_col),
        .rand_sonar_p2_row (rand_sonar_p2_row),
        .busy              (skill_busy_unused),
        .done              (skill_done),
        .done_skill        (skill_done_type),
        .p1_shove_ok       (p1_shove_ok),
        .p1_shove_idx      (p1_shove_idx),
        .p1_shove_col      (p1_shove_col),
        .p1_shove_row      (p1_shove_row),
        .p1_shove_dir      (p1_shove_dir),
        .p1_shove_hmask    (p1_shove_hmask),
        .p2_shove_ok       (p2_shove_ok),
        .p2_shove_idx      (p2_shove_idx),
        .p2_shove_col      (p2_shove_col),
        .p2_shove_row      (p2_shove_row),
        .p2_shove_dir      (p2_shove_dir),
        .p2_shove_hmask    (p2_shove_hmask),
        .frz_target_p2     (frz_target_p2),
        .p1_rec_ok         (p1_rec_ok),
        .p1_rec_idx        (p1_rec_idx),
        .p1_rec_col        (p1_rec_col),
        .p1_rec_row        (p1_rec_row),
        .p1_rec_dir        (p1_rec_dir),
        .p1_rec_new_hmask  (p1_rec_new_hmask),
        .p2_rec_ok         (p2_rec_ok),
        .p2_rec_idx        (p2_rec_idx),
        .p2_rec_col        (p2_rec_col),
        .p2_rec_row        (p2_rec_row),
        .p2_rec_dir        (p2_rec_dir),
        .p2_rec_new_hmask  (p2_rec_new_hmask),
        .snr_p1_col        (snr_p1_col),
        .snr_p1_row        (snr_p1_row),
        .snr_p1_det        (snr_p1_det),
        .snr_p2_col        (snr_p2_col),
        .snr_p2_row        (snr_p2_row),
        .snr_p2_det        (snr_p2_det)
    );

    wire        p1_tx_push, p2_tx_push;
    wire [7:0]  p1_tx_op, p2_tx_op;
    wire [39:0] p1_tx_pay, p2_tx_pay;
    wire        p1_tx_full, p2_tx_full;
    wire        p1_rx_valid, p2_rx_valid;
    wire [7:0]  p1_rx_op, p2_rx_op;
    wire [39:0] p1_rx_pay, p2_rx_pay;
    wire        p1_rx_pop, p2_rx_pop;

    master_bridge #(.HB_PERIOD(HB_PERIOD)) u_bridge (
        .clk              (clk),
        .rst_n            (rst_n),
        .sync_state_pay   (sync_state_pay),
        .p1_tx_push       (p1_tx_push),
        .p1_tx_op         (p1_tx_op),
        .p1_tx_pay        (p1_tx_pay),
        .p1_tx_full       (p1_tx_full),
        .p2_tx_push       (p2_tx_push),
        .p2_tx_op         (p2_tx_op),
        .p2_tx_pay        (p2_tx_pay),
        .p2_tx_full       (p2_tx_full),
        .p1_rx_valid      (p1_rx_valid),
        .p1_rx_op         (p1_rx_op),
        .p1_rx_pay        (p1_rx_pay),
        .p1_rx_pop        (p1_rx_pop),
        .p2_rx_valid      (p2_rx_valid),
        .p2_rx_op         (p2_rx_op),
        .p2_rx_pay        (p2_rx_pay),
        .p2_rx_pop        (p2_rx_pop),
        .link_p1_tx_req   (link_p1_tx_req),
        .link_p1_tx_op    (link_p1_tx_op),
        .link_p1_tx_pay   (link_p1_tx_pay),
        .link_p1_tx_busy  (link_p1_tx_busy),
        .link_p1_rx_valid (link_p1_rx_valid),
        .link_p1_rx_op    (link_p1_rx_op),
        .link_p1_rx_pay   (link_p1_rx_pay),
        .link_p2_tx_req   (link_p2_tx_req),
        .link_p2_tx_op    (link_p2_tx_op),
        .link_p2_tx_pay   (link_p2_tx_pay),
        .link_p2_tx_busy  (link_p2_tx_busy),
        .link_p2_rx_valid (link_p2_rx_valid),
        .link_p2_rx_op    (link_p2_rx_op),
        .link_p2_rx_pay   (link_p2_rx_pay)
    );

    master_game_fsm u_fsm (
        .clk                 (clk),
        .rst_n               (rst_n),
        .key_start           (key_start),
        .key_mode            (key_mode),
        .key_slot0           (key_slot0),
        .key_slot1           (key_slot1),
        .key_esc             (key_esc),
        .link_ok_p1          (link_ok_p1),
        .link_ok_p2          (link_ok_p2),
        .p1_rx_valid         (p1_rx_valid),
        .p1_rx_op            (p1_rx_op),
        .p1_rx_pay           (p1_rx_pay),
        .p1_rx_pop           (p1_rx_pop),
        .p2_rx_valid         (p2_rx_valid),
        .p2_rx_op            (p2_rx_op),
        .p2_rx_pay           (p2_rx_pay),
        .p2_rx_pop           (p2_rx_pop),
        .p1_tx_push          (p1_tx_push),
        .p1_tx_op            (p1_tx_op),
        .p1_tx_pay           (p1_tx_pay),
        .p1_tx_full          (p1_tx_full),
        .p2_tx_push          (p2_tx_push),
        .p2_tx_op            (p2_tx_op),
        .p2_tx_pay           (p2_tx_pay),
        .p2_tx_full          (p2_tx_full),
        .rand_card           (rand_card),
        .ships_flat          (ships_flat),
        .ships_alive         (ships_alive),
        .ships_hp_flat       (ships_hp_flat),
        .p1_hp               (p1_hp),
        .p2_hp               (p2_hp),
        .ships_seg_flat      (ships_seg_flat),
        .screen              (screen),
        .turn                (turn),
        .winner              (winner),
        .round_limit_en      (round_limit_en),
        .rounds_left         (rounds_left),
        .round_half          (round_half),
        .p1_ready            (p1_ready),
        .p2_ready            (p2_ready),
        .freeze_p1           (freeze_p1),
        .freeze_p2           (freeze_p2),
        .slot0               (slot0),
        .slot1               (slot1),
        .charge_move_cnt     (charge_move_cnt),
        .last_skill          (last_skill),
        .last_skill_seq      (last_skill_seq),
        .sonar_ttl           (sonar_ttl),
        .sonar_p1_col        (sonar_p1_col),
        .sonar_p1_row        (sonar_p1_row),
        .sonar_p1_det        (sonar_p1_det),
        .sonar_p2_col        (sonar_p2_col),
        .sonar_p2_row        (sonar_p2_row),
        .sonar_p2_det        (sonar_p2_det),
        .sync_state_pay      (sync_state_pay),
        .clear_board         (clear_board),
        .p1_ship_we          (p1_ship_we),
        .p1_ship_widx        (p1_ship_widx),
        .p1_ship_wcol        (p1_ship_wcol),
        .p1_ship_wrow        (p1_ship_wrow),
        .p1_ship_wdir        (p1_ship_wdir),
        .p1_ship_whmask      (p1_ship_whmask),
        .p2_ship_we          (p2_ship_we),
        .p2_ship_widx        (p2_ship_widx),
        .p2_ship_wcol        (p2_ship_wcol),
        .p2_ship_wrow        (p2_ship_wrow),
        .p2_ship_wdir        (p2_ship_wdir),
        .p2_ship_whmask      (p2_ship_whmask),
        .mark_we             (mark_we),
        .mark_wcol           (mark_wcol),
        .mark_wrow           (mark_wrow),
        .mark_wval           (mark_wval),
        .ctrl_we             (ctrl_we),
        .ctrl_screen_in      (ctrl_screen_in),
        .ctrl_turn_in        (ctrl_turn_in),
        .ctrl_winner_in      (ctrl_winner_in),
        .ctrl_round_lim_en_in(ctrl_round_lim_en_in),
        .ctrl_rounds_left_in (ctrl_rounds_left_in),
        .ctrl_round_half_in  (ctrl_round_half_in),
        .ctrl_p1_ready_in    (ctrl_p1_ready_in),
        .ctrl_p2_ready_in    (ctrl_p2_ready_in),
        .ctrl_freeze_p1_in   (ctrl_freeze_p1_in),
        .ctrl_freeze_p2_in   (ctrl_freeze_p2_in),
        .skill_we            (skill_we),
        .skill_slot0_in      (skill_slot0_in),
        .skill_slot1_in      (skill_slot1_in),
        .skill_charge_cnt_in (skill_charge_cnt_in),
        .skill_last_in       (skill_last_in),
        .skill_last_seq_in   (skill_last_seq_in),
        .sonar_we            (sonar_we),
        .sonar_ttl_in        (sonar_ttl_in),
        .sonar_p1_col_in     (sonar_p1_col_in),
        .sonar_p1_row_in     (sonar_p1_row_in),
        .sonar_p1_det_in     (sonar_p1_det_in),
        .sonar_p2_col_in     (sonar_p2_col_in),
        .sonar_p2_row_in     (sonar_p2_row_in),
        .sonar_p2_det_in     (sonar_p2_det_in),
        .skill_start         (skill_start),
        .skill_type          (skill_type),
        .skill_done          (skill_done),
        .skill_done_type     (skill_done_type),
        .p1_shove_ok         (p1_shove_ok),
        .p1_shove_idx        (p1_shove_idx),
        .p1_shove_col        (p1_shove_col),
        .p1_shove_row        (p1_shove_row),
        .p1_shove_dir        (p1_shove_dir),
        .p1_shove_hmask      (p1_shove_hmask),
        .p2_shove_ok         (p2_shove_ok),
        .p2_shove_idx        (p2_shove_idx),
        .p2_shove_col        (p2_shove_col),
        .p2_shove_row        (p2_shove_row),
        .p2_shove_dir        (p2_shove_dir),
        .p2_shove_hmask      (p2_shove_hmask),
        .frz_target_p2       (frz_target_p2),
        .p1_rec_ok           (p1_rec_ok),
        .p1_rec_idx          (p1_rec_idx),
        .p1_rec_col          (p1_rec_col),
        .p1_rec_row          (p1_rec_row),
        .p1_rec_dir          (p1_rec_dir),
        .p1_rec_new_hmask    (p1_rec_new_hmask),
        .p2_rec_ok           (p2_rec_ok),
        .p2_rec_idx          (p2_rec_idx),
        .p2_rec_col          (p2_rec_col),
        .p2_rec_row          (p2_rec_row),
        .p2_rec_dir          (p2_rec_dir),
        .p2_rec_new_hmask    (p2_rec_new_hmask),
        .snr_p1_col          (snr_p1_col),
        .snr_p1_row          (snr_p1_row),
        .snr_p1_det          (snr_p1_det),
        .snr_p2_col          (snr_p2_col),
        .snr_p2_row          (snr_p2_row),
        .snr_p2_det          (snr_p2_det)
    );

endmodule
