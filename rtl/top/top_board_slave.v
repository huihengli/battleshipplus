`timescale 1ns / 1ps

// module: top_board_slave
// purpose: Parameterized Slave top-level integration for Digilent Nexys 4 DDR.
//            - IS_P2 = 0: Board 1 (Player 1, cols A-G, Pmod JA <-> Master Pmod JC)
//            - IS_P2 = 1: Board 2 (Player 2, cols H-N, Pmod JC <-> Master Pmod JA)
//          integrates:
//            - clk_gen_vga (phase-aligned 100 MHz system + 25 MHz VGA pixel clocks)
//            - physical UART + Layer-2 link_ctrl
//            - PS/2 keyboard receiver + Scancode Set 2 decoder
//            - slave_core (private view mirror, local placement/aim FSM, auto RESYNC_REQ)
//            - 640x480 @ 60 Hz private fog-of-war VGA renderer + status LED diagnostics

module top_board_slave #(
    parameter [0:0]   IS_P2         = 1'b0,
    parameter integer INTERBYTE_TO  = 100_000,     // 1 ms at 100 MHz
    parameter integer ACK_TO        = 1_000_000,   // 10 ms
    parameter integer LINK_TO       = 50_000_000,  // 500 ms
    parameter integer KA_PERIOD     = 20_000_000,  // 200 ms keepalive
    parameter integer BANNER_CYCLES = 300_000_000, // 3.0 s event banner hold
    parameter integer PS2_BIT_TO    = 100_000      // 1 ms PS/2 inter-bit timeout
)(
    input  wire        clk,        // E3: 100 MHz oscillator
    input  wire        rst_n,      // C12: CPU_RESETN (active-low)

    // USB-HID PS/2 keyboard
    input  wire        ps2_clk,    // F4
    input  wire        ps2_data,   // B2

    // Inter-board UART (JA on P1, JC on P2)
    output wire        uart_tx,
    input  wire        uart_rx,

    // Diagnostics & VGA (640x480 @ 60 Hz RGB444)
    output wire [15:0] led,
    output wire        vga_hs,
    output wire        vga_vs,
    output wire [3:0]  vga_r,
    output wire [3:0]  vga_g,
    output wire [3:0]  vga_b
);

    `include "game_defs.vh"

    // -------------------------------------------------------------------------
    // 1. Phase-aligned 100 MHz / 25 MHz Clock & Reset Generation
    // -------------------------------------------------------------------------
    wire clk_100, clk_25, mmcm_locked, rst_100_n, rst_25_n;

    clk_gen_vga u_clk (
        .clk_in_100m (clk),
        .rst_n       (rst_n),
        .clk_100     (clk_100),
        .clk_25      (clk_25),
        .locked      (mmcm_locked),
        .rst_100_n   (rst_100_n),
        .rst_25_n    (rst_25_n)
    );

    // -------------------------------------------------------------------------
    // 2. Inter-Board UART (Layer 1) + Reliable Packet Link (Layer 2)
    // -------------------------------------------------------------------------
    wire       rx_tick, tx_tick;
    wire       rx_sync, u_tx_start, u_tx_busy, u_tx_done_unused;
    wire [7:0] u_tx_data, u_rx_data;
    wire       u_rx_valid, u_rx_ferr;
    wire       pkt_tx_req, pkt_tx_busy, pkt_rx_valid;
    wire [7:0] pkt_tx_op, pkt_rx_op;
    wire [39:0] pkt_tx_pay, pkt_rx_pay;
    wire       link_ok;
    wire [7:0] link_err_cnt;

    baud_gen u_baud (
        .clk     (clk_100),
        .rst_n   (rst_100_n),
        .rx_tick (rx_tick),
        .tx_tick (tx_tick)
    );

    sync_2ff u_sync_rx (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .async_in (uart_rx),
        .sync_out (rx_sync)
    );

    uart_tx u_uart_tx (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .tx_tick  (tx_tick),
        .tx_start (u_tx_start),
        .tx_data  (u_tx_data),
        .tx_busy  (u_tx_busy),
        .tx_done  (u_tx_done_unused),
        .uart_tx  (uart_tx)
    );

    uart_rx u_uart_rx (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .rx_tick      (rx_tick),
        .rx_sync      (rx_sync),
        .rx_data      (u_rx_data),
        .rx_valid     (u_rx_valid),
        .rx_frame_err (u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO (INTERBYTE_TO),
        .ACK_TO       (ACK_TO),
        .LINK_TO      (LINK_TO)
    ) u_link (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .tx_start     (u_tx_start),
        .tx_data      (u_tx_data),
        .tx_busy      (u_tx_busy),
        .rx_data      (u_rx_data),
        .rx_valid     (u_rx_valid),
        .rx_frame_err (u_rx_ferr),
        .pkt_tx_req   (pkt_tx_req),
        .pkt_tx_op    (pkt_tx_op),
        .pkt_tx_pay   (pkt_tx_pay),
        .pkt_tx_busy  (pkt_tx_busy),
        .pkt_rx_valid (pkt_rx_valid),
        .pkt_rx_op    (pkt_rx_op),
        .pkt_rx_pay   (pkt_rx_pay),
        .link_ok      (link_ok),
        .link_err_cnt (link_err_cnt)
    );

    // -------------------------------------------------------------------------
    // 3. PS/2 Keyboard Input Stack (100 MHz domain)
    // -------------------------------------------------------------------------
    wire [7:0] ps2_byte;
    wire       ps2_valid, ps2_err;

    ps2_rx #(.BIT_TIMEOUT(PS2_BIT_TO)) u_ps2_rx (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .ps2_clk  (ps2_clk),
        .ps2_data (ps2_data),
        .rx_data  (ps2_byte),
        .rx_valid (ps2_valid),
        .rx_err   (ps2_err)
    );

    wire key_up, key_dn, key_lt, key_rt, key_rot;
    wire key_sel1, key_sel2, key_sel3, key_tab, key_ok;
    wire key_mode_unused, key_esc_unused, ps2_any_unused;
    wire [7:0] ps2_last_unused;

    ps2_key_decoder u_ps2_dec (
        .clk           (clk_100),
        .rst_n         (rst_100_n),
        .scancode      (ps2_byte),
        .sc_valid      (ps2_valid),
        .sc_err        (ps2_err),
        .key_up        (key_up),
        .key_dn        (key_dn),
        .key_lt        (key_lt),
        .key_rt        (key_rt),
        .key_rot       (key_rot),
        .key_sel1      (key_sel1),
        .key_sel2      (key_sel2),
        .key_sel3      (key_sel3),
        .key_tab       (key_tab),
        .key_ok        (key_ok),
        .key_mode      (key_mode_unused),
        .key_esc       (key_esc_unused),
        .any_key_pulse (ps2_any_unused),
        .last_scancode (ps2_last_unused)
    );

    // -------------------------------------------------------------------------
    // 4. Slave Local Game Core & Private View Mirror (Layer 3, 100 MHz domain)
    // -------------------------------------------------------------------------
    wire [35:0]  own_ships_flat, enemy_ships_flat;
    wire [2:0]   own_ships_alive, enemy_ships_alive, enemy_ships_revealed;
    wire [223:0] shot_marks;
    wire [1:0]   sel_ship;
    wire         local_ready;
    wire [3:0]   aim_col;
    wire [2:0]   aim_row;
    wire         fire_pending_unused, place_err_unused;
    wire [1:0]   screen, turn, winner;
    wire         round_limit_en;
    wire [3:0]   rounds_left;
    wire         p1_ready, p2_ready, freeze_p1, freeze_p2;
    wire [2:0]   p1_hp, p2_hp;
    wire [2:0]   slot0, slot1;
    wire         charge_move_cnt;
    wire [1:0]   last_skill_unused;
    wire [3:0]   last_skill_seq_unused;
    wire         sync_rx_seen_unused;
    wire         sonar_valid, sonar_det;
    wire [1:0]   sonar_ttl;
    wire [3:0]   sonar_col;
    wire [2:0]   sonar_row;
    wire         banner_pulse_unused, banner_active;
    wire [1:0]   banner_skill;

    slave_core #(
        .IS_P2         (IS_P2),
        .KA_PERIOD     (KA_PERIOD),
        .BANNER_CYCLES (BANNER_CYCLES)
    ) u_slave_core (
        .clk                  (clk_100),
        .rst_n                (rst_100_n),
        .key_up               (key_up),
        .key_dn               (key_dn),
        .key_lt               (key_lt),
        .key_rt               (key_rt),
        .key_rot              (key_rot),
        .key_sel1             (key_sel1),
        .key_sel2             (key_sel2),
        .key_sel3             (key_sel3),
        .key_tab              (key_tab),
        .key_ok               (key_ok),
        .link_tx_req          (pkt_tx_req),
        .link_tx_op           (pkt_tx_op),
        .link_tx_pay          (pkt_tx_pay),
        .link_tx_busy         (pkt_tx_busy),
        .link_rx_valid        (pkt_rx_valid),
        .link_rx_op           (pkt_rx_op),
        .link_rx_pay          (pkt_rx_pay),
        .link_ok              (link_ok),
        .own_ships_flat       (own_ships_flat),
        .own_ships_alive      (own_ships_alive),
        .enemy_ships_flat     (enemy_ships_flat),
        .enemy_ships_alive    (enemy_ships_alive),
        .enemy_ships_revealed (enemy_ships_revealed),
        .shot_marks           (shot_marks),
        .sel_ship             (sel_ship),
        .local_ready          (local_ready),
        .aim_col              (aim_col),
        .aim_row              (aim_row),
        .fire_pending         (fire_pending_unused),
        .place_err_pulse      (place_err_unused),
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
        .last_skill           (last_skill_unused),
        .last_skill_seq       (last_skill_seq_unused),
        .sync_rx_seen         (sync_rx_seen_unused),
        .sonar_valid          (sonar_valid),
        .sonar_ttl            (sonar_ttl),
        .sonar_col            (sonar_col),
        .sonar_row            (sonar_row),
        .sonar_det            (sonar_det),
        .banner_pulse         (banner_pulse_unused),
        .banner_active        (banner_active),
        .banner_skill         (banner_skill)
    );

    // -------------------------------------------------------------------------
    // 5. Private Fog-of-War 640x480 @ 60 Hz VGA Renderer (25 MHz domain)
    // -------------------------------------------------------------------------
    wire [9:0] pix_x, pix_y;
    wire       video_active, frame_tick_unused, hsync_raw, vsync_raw;

    wire [71:0] vga_ships_flat    = IS_P2 ? {own_ships_flat,   enemy_ships_flat}
                                          : {enemy_ships_flat, own_ships_flat};
    wire [5:0]  vga_ships_alive   = IS_P2 ? {own_ships_alive,   enemy_ships_alive}
                                          : {enemy_ships_alive, own_ships_alive};
    wire [5:0]  vga_ships_visible = IS_P2 ? {3'b111, enemy_ships_revealed}
                                          : {enemy_ships_revealed, 3'b111};

    vga_timing u_vga_timing (
        .clk_pix      (clk_25),
        .rst_n        (rst_25_n),
        .pix_x        (pix_x),
        .pix_y        (pix_y),
        .video_active (video_active),
        .frame_tick   (frame_tick_unused),
        .hsync        (hsync_raw),
        .vsync        (vsync_raw)
    );

    vga_renderer #(
        .VIEW_MASTER (1'b0),
        .IS_P2       (IS_P2)
    ) u_vga_render (
        .clk_pix        (clk_25),
        .rst_n          (rst_25_n),
        .pix_x          (pix_x),
        .pix_y          (pix_y),
        .video_active   (video_active),
        .hsync_in       (hsync_raw),
        .vsync_in       (vsync_raw),
        .ships_flat     (vga_ships_flat),
        .ships_alive    (vga_ships_alive),
        .ships_visible  (vga_ships_visible),
        .shot_marks     (shot_marks),
        .screen         (screen),
        .turn           (turn),
        .winner         (winner),
        .round_limit_en (round_limit_en),
        .rounds_left    (rounds_left),
        .p1_ready       (p1_ready),
        .p2_ready       (p2_ready),
        .freeze_p1      (freeze_p1),
        .freeze_p2      (freeze_p2),
        .p1_hp          (p1_hp),
        .p2_hp          (p2_hp),
        .slot0          (slot0),
        .slot1          (slot1),
        .charge_move_cnt(charge_move_cnt),
        .sonar_ttl      (sonar_ttl),
        .sonar_p1_valid (IS_P2 ? 1'b0 : sonar_valid),
        .sonar_p1_col   (sonar_col),
        .sonar_p1_row   (sonar_row),
        .sonar_p1_det   (sonar_det),
        .sonar_p2_valid (IS_P2 ? sonar_valid : 1'b0),
        .sonar_p2_col   (sonar_col),
        .sonar_p2_row   (sonar_row),
        .sonar_p2_det   (sonar_det),
        .sel_ship       (sel_ship),
        .local_ready    (local_ready),
        .aim_col        (aim_col),
        .aim_row        (aim_row),
        .banner_active  (banner_active),
        .banner_skill   (banner_skill),
        .link_ok_p1     (link_ok),
        .link_ok_p2     (1'b1),
        .vga_hs         (vga_hs),
        .vga_vs         (vga_vs),
        .vga_r          (vga_r),
        .vga_g          (vga_g),
        .vga_b          (vga_b)
    );

    // -------------------------------------------------------------------------
    // 6. Board Diagnostic LEDs
    // -------------------------------------------------------------------------
    wire my_turn = (turn == (IS_P2 ? TURN_P2 : TURN_P1));

    assign led[0]    = link_ok;
    assign led[1]    = IS_P2;
    assign led[2]    = mmcm_locked;
    assign led[3]    = (screen == SCR_PLACEMENT) ? local_ready : my_turn;
    assign led[5:4]  = screen;
    assign led[7:6]  = turn;
    assign led[15:8] = link_err_cnt;

endmodule
