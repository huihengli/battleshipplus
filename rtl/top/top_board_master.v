`timescale 1ns / 1ps

// module: top_board_master
// purpose: Board 3 (Master / Host / Referee) complete top-level integration for Nexys 4 DDR.
//          integrates:
//            - clk_gen_vga (phase-aligned 100 MHz system + 25 MHz VGA pixel clocks)
//            - 2x physical UART + Layer-2 link_ctrl (JC <-> Board 1 P1, JA <-> Board 2 P2)
//            - PS/2 keyboard receiver + Scancode Set 2 decoder
//            - master_core (authoritative FSM, state, 4 global skills, dual-link bridge)
//            - 640x480 @ 60 Hz global God-Eye VGA renderer + status LED diagnostics

module top_board_master #(
    parameter integer INTERBYTE_TO = 100_000,     // 1 ms at 100 MHz
    parameter integer ACK_TO       = 1_000_000,   // 10 ms
    parameter integer LINK_TO      = 50_000_000,  // 500 ms
    parameter integer HB_PERIOD    = 10_000_000,  // 100 ms SYNC_STATE heartbeat
    parameter integer PS2_BIT_TO   = 100_000,     // 1 ms PS/2 inter-bit timeout
    parameter [31:0]  PRNG_SEED    = 32'hACE1_BEEF
)(
    input  wire        clk,        // E3: 100 MHz oscillator
    input  wire        rst_n,      // C12: CPU_RESETN (active-low)

    // USB-HID PS/2 keyboard
    input  wire        ps2_clk,    // F4
    input  wire        ps2_data,   // B2

    // Link 1: Pmod JC <-> Board 1 (Slave P1) Pmod JA
    input  wire        p1_uart_rx, // K1 (JC1)
    output wire        p1_uart_tx, // F6 (JC2)

    // Link 2: Pmod JA <-> Board 2 (Slave P2) Pmod JC
    output wire        p2_uart_tx, // C17 (JA1)
    input  wire        p2_uart_rx, // D18 (JA2)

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
    // 2. Dual Inter-Board UART (Layer 1) + Reliable Packet Links (Layer 2)
    // -------------------------------------------------------------------------
    wire rx_tick, tx_tick;

    baud_gen u_baud (
        .clk     (clk_100),
        .rst_n   (rst_100_n),
        .rx_tick (rx_tick),
        .tx_tick (tx_tick)
    );

    // Link 1 (P1)
    wire       p1_rx_sync, p1_u_tx_start, p1_u_tx_busy, p1_u_tx_done_unused;
    wire [7:0] p1_u_tx_data, p1_u_rx_data;
    wire       p1_u_rx_valid, p1_u_rx_ferr;
    wire       p1_pkt_tx_req, p1_pkt_tx_busy, p1_pkt_rx_valid;
    wire [7:0] p1_pkt_tx_op, p1_pkt_rx_op;
    wire [39:0] p1_pkt_tx_pay, p1_pkt_rx_pay;
    wire       link_ok_p1;
    wire [7:0] link_err_p1;

    sync_2ff u_sync_p1 (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .async_in (p1_uart_rx),
        .sync_out (p1_rx_sync)
    );

    uart_tx u_uart_tx_p1 (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .tx_tick  (tx_tick),
        .tx_start (p1_u_tx_start),
        .tx_data  (p1_u_tx_data),
        .tx_busy  (p1_u_tx_busy),
        .tx_done  (p1_u_tx_done_unused),
        .uart_tx  (p1_uart_tx)
    );

    uart_rx u_uart_rx_p1 (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .rx_tick      (rx_tick),
        .rx_sync      (p1_rx_sync),
        .rx_data      (p1_u_rx_data),
        .rx_valid     (p1_u_rx_valid),
        .rx_frame_err (p1_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO (INTERBYTE_TO),
        .ACK_TO       (ACK_TO),
        .LINK_TO      (LINK_TO)
    ) u_link_p1 (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .tx_start     (p1_u_tx_start),
        .tx_data      (p1_u_tx_data),
        .tx_busy      (p1_u_tx_busy),
        .rx_data      (p1_u_rx_data),
        .rx_valid     (p1_u_rx_valid),
        .rx_frame_err (p1_u_rx_ferr),
        .pkt_tx_req   (p1_pkt_tx_req),
        .pkt_tx_op    (p1_pkt_tx_op),
        .pkt_tx_pay   (p1_pkt_tx_pay),
        .pkt_tx_busy  (p1_pkt_tx_busy),
        .pkt_rx_valid (p1_pkt_rx_valid),
        .pkt_rx_op    (p1_pkt_rx_op),
        .pkt_rx_pay   (p1_pkt_rx_pay),
        .link_ok      (link_ok_p1),
        .link_err_cnt (link_err_p1)
    );

    // Link 2 (P2)
    wire       p2_rx_sync, p2_u_tx_start, p2_u_tx_busy, p2_u_tx_done_unused;
    wire [7:0] p2_u_tx_data, p2_u_rx_data;
    wire       p2_u_rx_valid, p2_u_rx_ferr;
    wire       p2_pkt_tx_req, p2_pkt_tx_busy, p2_pkt_rx_valid;
    wire [7:0] p2_pkt_tx_op, p2_pkt_rx_op;
    wire [39:0] p2_pkt_tx_pay, p2_pkt_rx_pay;
    wire       link_ok_p2;
    wire [7:0] link_err_p2;

    sync_2ff u_sync_p2 (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .async_in (p2_uart_rx),
        .sync_out (p2_rx_sync)
    );

    uart_tx u_uart_tx_p2 (
        .clk      (clk_100),
        .rst_n    (rst_100_n),
        .tx_tick  (tx_tick),
        .tx_start (p2_u_tx_start),
        .tx_data  (p2_u_tx_data),
        .tx_busy  (p2_u_tx_busy),
        .tx_done  (p2_u_tx_done_unused),
        .uart_tx  (p2_uart_tx)
    );

    uart_rx u_uart_rx_p2 (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .rx_tick      (rx_tick),
        .rx_sync      (p2_rx_sync),
        .rx_data      (p2_u_rx_data),
        .rx_valid     (p2_u_rx_valid),
        .rx_frame_err (p2_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO (INTERBYTE_TO),
        .ACK_TO       (ACK_TO),
        .LINK_TO      (LINK_TO)
    ) u_link_p2 (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .tx_start     (p2_u_tx_start),
        .tx_data      (p2_u_tx_data),
        .tx_busy      (p2_u_tx_busy),
        .rx_data      (p2_u_rx_data),
        .rx_valid     (p2_u_rx_valid),
        .rx_frame_err (p2_u_rx_ferr),
        .pkt_tx_req   (p2_pkt_tx_req),
        .pkt_tx_op    (p2_pkt_tx_op),
        .pkt_tx_pay   (p2_pkt_tx_pay),
        .pkt_tx_busy  (p2_pkt_tx_busy),
        .pkt_rx_valid (p2_pkt_rx_valid),
        .pkt_rx_op    (p2_pkt_rx_op),
        .pkt_rx_pay   (p2_pkt_rx_pay),
        .link_ok      (link_ok_p2),
        .link_err_cnt (link_err_p2)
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

    wire ps2_up_unused, ps2_dn_unused, ps2_lt, ps2_rt, ps2_rot_unused;
    wire ps2_sel1, ps2_sel2, ps2_sel3_unused, ps2_tab_unused;
    wire ps2_ok, ps2_mode, ps2_esc;
    wire ps2_any_unused;
    wire [7:0] ps2_last_unused;

    ps2_key_decoder u_ps2_dec (
        .clk           (clk_100),
        .rst_n         (rst_100_n),
        .scancode      (ps2_byte),
        .sc_valid      (ps2_valid),
        .sc_err        (ps2_err),
        .key_up        (ps2_up_unused),
        .key_dn        (ps2_dn_unused),
        .key_lt        (ps2_lt),
        .key_rt        (ps2_rt),
        .key_rot       (ps2_rot_unused),
        .key_sel1      (ps2_sel1),
        .key_sel2      (ps2_sel2),
        .key_sel3      (ps2_sel3_unused),
        .key_tab       (ps2_tab_unused),
        .key_ok        (ps2_ok),
        .key_mode      (ps2_mode),
        .key_esc       (ps2_esc),
        .any_key_pulse (ps2_any_unused),
        .last_scancode (ps2_last_unused)
    );

    // Master key bindings per docs/game_design_spec.md Section 5.1
    wire m_key_start = ps2_ok;
    wire m_key_mode  = ps2_mode | ps2_lt | ps2_rt;
    wire m_key_slot0 = ps2_sel1;
    wire m_key_slot1 = ps2_sel2;
    wire m_key_esc   = ps2_esc;

    // -------------------------------------------------------------------------
    // 4. Master Authoritative Game Engine (Layer 3, 100 MHz domain)
    // -------------------------------------------------------------------------
    wire [71:0]  ships_flat;
    wire [5:0]   ships_alive;
    wire [2:0]   p1_hp, p2_hp;
    wire [223:0] shot_marks;
    wire [1:0]   screen, turn, winner;
    wire         round_limit_en;
    wire [3:0]   rounds_left;
    wire         p1_ready, p2_ready, freeze_p1, freeze_p2;
    wire [2:0]   slot0, slot1;
    wire         charge_move_cnt;
    wire [1:0]   last_skill_unused;
    wire [3:0]   last_skill_seq_unused;
    wire [1:0]   sonar_ttl;
    wire [3:0]   sonar_p1_col, sonar_p2_col;
    wire [2:0]   sonar_p1_row, sonar_p2_row;
    wire         sonar_p1_det, sonar_p2_det;

    master_core #(
        .HB_PERIOD (HB_PERIOD),
        .PRNG_SEED (PRNG_SEED)
    ) u_master_core (
        .clk              (clk_100),
        .rst_n            (rst_100_n),
        .key_start        (m_key_start),
        .key_mode         (m_key_mode),
        .key_slot0        (m_key_slot0),
        .key_slot1        (m_key_slot1),
        .key_esc          (m_key_esc),
        .link_p1_tx_req   (p1_pkt_tx_req),
        .link_p1_tx_op    (p1_pkt_tx_op),
        .link_p1_tx_pay   (p1_pkt_tx_pay),
        .link_p1_tx_busy  (p1_pkt_tx_busy),
        .link_p1_rx_valid (p1_pkt_rx_valid),
        .link_p1_rx_op    (p1_pkt_rx_op),
        .link_p1_rx_pay   (p1_pkt_rx_pay),
        .link_ok_p1       (link_ok_p1),
        .link_p2_tx_req   (p2_pkt_tx_req),
        .link_p2_tx_op    (p2_pkt_tx_op),
        .link_p2_tx_pay   (p2_pkt_tx_pay),
        .link_p2_tx_busy  (p2_pkt_tx_busy),
        .link_p2_rx_valid (p2_pkt_rx_valid),
        .link_p2_rx_op    (p2_pkt_rx_op),
        .link_p2_rx_pay   (p2_pkt_rx_pay),
        .link_ok_p2       (link_ok_p2),
        .ships_flat       (ships_flat),
        .ships_alive      (ships_alive),
        .p1_hp            (p1_hp),
        .p2_hp            (p2_hp),
        .shot_marks       (shot_marks),
        .screen           (screen),
        .turn             (turn),
        .winner           (winner),
        .round_limit_en   (round_limit_en),
        .rounds_left      (rounds_left),
        .p1_ready         (p1_ready),
        .p2_ready         (p2_ready),
        .freeze_p1        (freeze_p1),
        .freeze_p2        (freeze_p2),
        .slot0            (slot0),
        .slot1            (slot1),
        .charge_move_cnt  (charge_move_cnt),
        .last_skill       (last_skill_unused),
        .last_skill_seq   (last_skill_seq_unused),
        .sonar_ttl        (sonar_ttl),
        .sonar_p1_col     (sonar_p1_col),
        .sonar_p1_row     (sonar_p1_row),
        .sonar_p1_det     (sonar_p1_det),
        .sonar_p2_col     (sonar_p2_col),
        .sonar_p2_row     (sonar_p2_row),
        .sonar_p2_det     (sonar_p2_det)
    );

    // -------------------------------------------------------------------------
    // 5. Global God-Eye 640x480 @ 60 Hz VGA Renderer (25 MHz domain)
    // -------------------------------------------------------------------------
    wire [9:0] pix_x, pix_y;
    wire       video_active, frame_tick_unused, hsync_raw, vsync_raw;
    wire       sonar_on = (sonar_ttl != 2'd0);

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
        .VIEW_MASTER (1'b1),
        .IS_P2       (1'b0)
    ) u_vga_render (
        .clk_pix        (clk_25),
        .rst_n          (rst_25_n),
        .pix_x          (pix_x),
        .pix_y          (pix_y),
        .video_active   (video_active),
        .hsync_in       (hsync_raw),
        .vsync_in       (vsync_raw),
        .ships_flat     (ships_flat),
        .ships_alive    (ships_alive),
        .ships_visible  (6'b111_111), // Global God-Eye view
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
        .sonar_p1_valid (sonar_on),
        .sonar_p1_col   (sonar_p1_col),
        .sonar_p1_row   (sonar_p1_row),
        .sonar_p1_det   (sonar_p1_det),
        .sonar_p2_valid (sonar_on),
        .sonar_p2_col   (sonar_p2_col),
        .sonar_p2_row   (sonar_p2_row),
        .sonar_p2_det   (sonar_p2_det),
        .sel_ship       (SHIP_BB),
        .local_ready    (1'b0),
        .aim_col        (4'd0),
        .aim_row        (3'd0),
        .banner_active  (1'b0),
        .banner_skill   (LAST_SHOVE),
        .link_ok_p1     (link_ok_p1),
        .link_ok_p2     (link_ok_p2),
        .vga_hs         (vga_hs),
        .vga_vs         (vga_vs),
        .vga_r          (vga_r),
        .vga_g          (vga_g),
        .vga_b          (vga_b)
    );

    // -------------------------------------------------------------------------
    // 6. Board Diagnostic LEDs
    // -------------------------------------------------------------------------
    assign led[0]     = link_ok_p1;
    assign led[1]     = link_ok_p2;
    assign led[2]     = mmcm_locked;
    assign led[3]     = round_limit_en;
    assign led[5:4]   = screen;
    assign led[7:6]   = turn;
    assign led[11:8]  = link_err_p1[3:0];
    assign led[15:12] = link_err_p2[3:0];

endmodule
