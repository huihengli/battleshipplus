`timescale 1ns / 1ps

// module: top_board_slave
// purpose: Parameterized Slave top-level integration for Digilent Nexys 4 DDR (Group O).
//            - IS_P2 = 0: Board 1 (Player 1, cols A-G, Pmod JA <-> Master Pmod JD)
//            - IS_P2 = 1: Board 2 (Player 2, cols H-N, Pmod JD <-> Master Pmod JA)
//          integrates:
//            - clk_gen_vga (phase-aligned 100 MHz system + 25 MHz VGA pixel clocks)
//            - physical UART + Layer-2 link_ctrl
//            - PS/2 USB-HID keyboard + debounced BTNU/D/L/R/C backup controls
//            - SPI Mode-0 ADXL362 3-axis accelerometer (SW[1]: tilt move & shake-to-rotate)
//            - PWM mono audio SFX synthesizer (SW[0]: enable/mute)
//            - 8-digit multiplexed 7-segment display (SW[3]: HUD/Aim vs SPI X/Y hex)
//            - slave_core (private view mirror, local placement/aim FSM, auto RESYNC_REQ)
//            - 640x480 @ 60 Hz private fog-of-war VGA renderer with 100 px Group O Info Bar

module top_board_slave #(
    parameter [0:0]   IS_P2         = 1'b0,
    parameter integer INTERBYTE_TO  = 100_000,     // 1 ms at 100 MHz
    parameter integer ACK_TO        = 1_000_000,   // 10 ms
    parameter integer LINK_TO       = 50_000_000,  // 500 ms
    parameter integer KA_PERIOD     = 20_000_000,  // 200 ms keepalive
    parameter integer BANNER_CYCLES = 300_000_000, // 3.0 s event banner hold
    parameter integer PS2_BIT_TO    = 100_000,     // 1 ms PS/2 inter-bit timeout
    parameter integer BTN_DB_MAX    = 1_000_000    // 10 ms button debounce
)(
    input  wire        clk,        // E3: 100 MHz oscillator
    input  wire        rst_n,      // C12: CPU_RESETN (active-low)

    // User switches & pushbuttons
    input  wire [3:0]  sw,         // SW0:Audio, SW1:Tilt/Shake, SW2:CRT, SW3:Accel 7-Seg/Easter Egg
    input  wire        btn_u,      // M18: Move Up
    input  wire        btn_d,      // P18: Move Down
    input  wire        btn_l,      // P17: Move Left
    input  wire        btn_r,      // M17: Move Right
    input  wire        btn_c,      // N17: Ready / Fire

    // USB-HID PS/2 keyboard
    input  wire        ps2_clk,    // F4
    input  wire        ps2_data,   // B2

    // On-board ADXL362 SPI Accelerometer
    input  wire        acl_miso,   // E15
    output wire        acl_mosi,   // F14
    output wire        acl_sclk,   // F15
    output wire        acl_csn,    // D15

    // On-board Mono PWM Audio Out
    output wire        aud_pwm,    // A11
    output wire        aud_sd,     // D12

    // On-board 8-digit 7-Segment Display
    output wire [6:0]  seg,        // CA..CG (active-low)
    output wire        dp,         // H15 (active-low)
    output wire [7:0]  an,         // AN[7:0] (active-low)

    // Inter-board UART (JA on P1, JD on P2)
    output wire        uart_tx,
    input  wire        uart_rx,

    // Diagnostics, RGB Status LEDs (LD16/LD17) & VGA (640x480 @ 60 Hz RGB444)
    output wire [15:0] led,
    output wire        led16_r,
    output wire        led16_g,
    output wire        led16_b,
    output wire        led17_r,
    output wire        led17_g,
    output wire        led17_b,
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

    // 2-FF synchronize slide switches into 100 MHz domain
    (* ASYNC_REG = "TRUE" *) reg [3:0] sw_m;
    (* ASYNC_REG = "TRUE" *) reg [3:0] sw_s;
    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            sw_m <= 4'd0;
            sw_s <= 4'd0;
        end else begin
            sw_m <= sw;
            sw_s <= sw_m;
        end
    end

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
    // 3. PS/2 Keyboard, Debounced Pushbuttons & SPI Accelerometer Inputs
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

    wire [4:0] btn_p;
    wire [4:0] btn_lvl_unused;
    btn_debounce #(.DEBOUNCE_MAX(BTN_DB_MAX)) u_btns (
        .clk       (clk_100),
        .rst_n     (rst_100_n),
        .btn_raw   ({btn_c, btn_r, btn_l, btn_d, btn_u}),
        .btn_pulse (btn_p),
        .btn_level (btn_lvl_unused)
    );

    wire signed [7:0] acl_x, acl_y, acl_z_unused;
    wire              acl_valid_unused;
    wire              tilt_up, tilt_dn, tilt_lt, tilt_rt, shake_pulse;

    adxl362_spi u_accel (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .tilt_en      (sw_s[1]),
        .acl_miso     (acl_miso),
        .acl_mosi     (acl_mosi),
        .acl_sclk     (acl_sclk),
        .acl_csn      (acl_csn),
        .acl_x        (acl_x),
        .acl_y        (acl_y),
        .acl_z        (acl_z_unused),
        .sample_valid (acl_valid_unused),
        .tilt_up      (tilt_up),
        .tilt_dn      (tilt_dn),
        .tilt_lt      (tilt_lt),
        .tilt_rt      (tilt_rt),
        .shake_pulse  (shake_pulse)
    );

    // Unified player controls: PS/2 keyboard + on-board buttons + SPI tilt/shake
    wire in_up  = key_up  | btn_p[0] | tilt_up;
    wire in_dn  = key_dn  | btn_p[1] | tilt_dn;
    wire in_lt  = key_lt  | btn_p[2] | tilt_lt;
    wire in_rt  = key_rt  | btn_p[3] | tilt_rt;
    wire in_rot = key_rot | shake_pulse;
    wire in_ok  = key_ok  | btn_p[4];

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
    wire         fire_pending_unused, place_err_pulse;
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
    wire         banner_pulse, banner_active;
    wire [1:0]   banner_skill;

    slave_core #(
        .IS_P2         (IS_P2),
        .KA_PERIOD     (KA_PERIOD),
        .BANNER_CYCLES (BANNER_CYCLES)
    ) u_slave_core (
        .clk                  (clk_100),
        .rst_n                (rst_100_n),
        .key_up               (in_up),
        .key_dn               (in_dn),
        .key_lt               (in_lt),
        .key_rt               (in_rt),
        .key_rot              (in_rot),
        .key_sel1             (key_sel1),
        .key_sel2             (key_sel2),
        .key_sel3             (key_sel3),
        .key_tab              (key_tab),
        .key_ok               (in_ok),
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
        .place_err_pulse      (place_err_pulse),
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
        .banner_pulse         (banner_pulse),
        .banner_active        (banner_active),
        .banner_skill         (banner_skill)
    );

    // -------------------------------------------------------------------------
    // 5. PWM Audio SFX & 8-Digit 7-Segment Telemetry Display
    // -------------------------------------------------------------------------
    reg [1:0] prev_screen;
    reg [2:0] prev_p1_hp, prev_p2_hp;
    reg [2:0] prev_own_alive, prev_en_rev;

    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            prev_screen    <= SCR_MENU;
            prev_p1_hp     <= FLEET_MAX_HP;
            prev_p2_hp     <= FLEET_MAX_HP;
            prev_own_alive <= 3'b111;
            prev_en_rev    <= 3'b000;
        end else begin
            prev_screen    <= screen;
            prev_p1_hp     <= p1_hp;
            prev_p2_hp     <= p2_hp;
            prev_own_alive <= own_ships_alive;
            prev_en_rev    <= enemy_ships_revealed;
        end
    end

    wire sfx_win   = (screen == SCR_VICTORY) && (prev_screen != SCR_VICTORY);
    wire sfx_sunk  = (screen == SCR_BATTLE)  &&
                     (((prev_own_alive & ~own_ships_alive) != 3'd0) ||
                      ((~prev_en_rev & enemy_ships_revealed) != 3'd0));
    wire sfx_hit   = (screen == SCR_BATTLE)  && ((p1_hp < prev_p1_hp) || (p2_hp < prev_p2_hp));
    // Trigger miss SFX directly from deduplicated SHOT_RES packet so misses while Frozen still play
    wire sfx_miss  = pkt_rx_valid && (pkt_rx_op == OP_SHOT_RES) && (`SHOT_RESULT(pkt_rx_pay) == SHOT_MISS);
    wire sfx_click = in_up | in_dn | in_lt | in_rt | in_rot | in_ok | key_sel1 | key_sel2 | key_sel3 | key_tab;

    // 0.35 s blocked-placement flash & 0.25 s impact flash timers for VGA & RGB LD16
    reg [25:0] err_flash_cnt;
    reg [24:0] hit_flash_cnt;
    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            err_flash_cnt <= 26'd0;
            hit_flash_cnt <= 25'd0;
        end else begin
            if (place_err_pulse)                err_flash_cnt <= 26'd35_000_000;
            else if (err_flash_cnt != 26'd0)    err_flash_cnt <= err_flash_cnt - 26'd1;

            if (sfx_hit || sfx_sunk)            hit_flash_cnt <= 25'd25_000_000;
            else if (hit_flash_cnt != 25'd0)    hit_flash_cnt <= hit_flash_cnt - 25'd1;
        end
    end
    wire place_err_flash = (err_flash_cnt != 26'd0);
    wire hit_flash       = (hit_flash_cnt != 25'd0);

    audio_sfx u_audio (
        .clk       (clk_100),
        .rst_n     (rst_100_n),
        .audio_en  (sw_s[0]),
        .sfx_click (sfx_click),
        .sfx_miss  (sfx_miss),
        .sfx_hit   (sfx_hit),
        .sfx_sunk  (sfx_sunk),
        .sfx_skill (banner_pulse),
        .sfx_win   (sfx_win),
        .sfx_jam   (place_err_pulse),
        .aud_pwm   (aud_pwm),
        .aud_sd    (aud_sd)
    );

    rgb_status_leds #(
        .VIEW_MASTER (1'b0),
        .IS_P2       (IS_P2)
    ) u_rgb_leds (
        .clk          (clk_100),
        .rst_n        (rst_100_n),
        .screen       (screen),
        .turn         (turn),
        .link_ok      (link_ok),
        .ready_ok     (local_ready),
        .frozen       (IS_P2 ? freeze_p2 : freeze_p1),
        .skill_active (banner_active | (sonar_valid && (sonar_ttl != 2'd0))),
        .alert_flash  (place_err_flash | hit_flash),
        .led16_r      (led16_r),
        .led16_g      (led16_g),
        .led16_b      (led16_b),
        .led17_r      (led17_r),
        .led17_g      (led17_g),
        .led17_b      (led17_b)
    );

    seven_seg_mux #(
        .VIEW_MASTER (1'b0),
        .IS_P2       (IS_P2)
    ) u_7seg (
        .clk            (clk_100),
        .rst_n          (rst_100_n),
        .telem_mode     (sw_s[3]),
        .screen         (screen),
        .winner         (winner),
        .round_limit_en (round_limit_en),
        .rounds_left    (rounds_left),
        .p1_hp          (p1_hp),
        .p2_hp          (p2_hp),
        .sel_ship       (sel_ship),
        .local_ready    (local_ready),
        .aim_col        (aim_col),
        .aim_row        (aim_row),
        .acl_x          (acl_x),
        .acl_y          (acl_y),
        .seg            (seg),
        .dp             (dp),
        .an             (an)
    );

    // -------------------------------------------------------------------------
    // 6. Private Fog-of-War 640x480 @ 60 Hz VGA Renderer (25 MHz domain)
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
        .crt_mode       (sw_s[2]),
        .easter_egg     (sw_s[3]),
        .place_err_flash(place_err_flash),
        .hit_flash      (hit_flash),
        .vga_hs         (vga_hs),
        .vga_vs         (vga_vs),
        .vga_r          (vga_r),
        .vga_g          (vga_g),
        .vga_b          (vga_b)
    );

    // -------------------------------------------------------------------------
    // 7. Board Diagnostic LEDs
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
