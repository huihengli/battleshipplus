`timescale 1ns / 1ps
`default_nettype none

// module:  top_board_master
// author:  Kuku Dompreh (5707231), Huiheng (5697826), Antoine (5588504)
// purpose: board 3 (player 3 - master) top-level integration for nexys 4 ddr;
//          wires mmcm clocks, dual uart links, ps/2, buttons, sw[4] 2-board bot, adxl362 spi, audio, 7-seg, and vga

module top_board_master #(
    parameter integer INTERBYTE_TO = 100_000, // 1 ms at 100 MHz
    parameter integer ACK_TO = 1_000_000, // 10 ms
    parameter integer LINK_TO = 50_000_000, // 500 ms
    parameter integer HB_PERIOD = 10_000_000, // 100 ms SYNC_STATE heartbeat
    parameter integer PS2_BIT_TO = 100_000, // 1 ms ps/2 inter-bit timeout
    parameter integer BTN_DB_MAX = 1_000_000, // 10 ms button debounce
    parameter integer P2_BOT_DELAY = 75_000_000, // 0.75 s auto-P2 delay in 2-board mode
    parameter [31:0] PRNG_SEED = 32'hACE1_BEEF
)(
    input wire clk, // E3: 100 MHz oscillator
    input wire rst_n, // C12: active-low cpu reset

    // user switches and pushbuttons
    input wire [4:0] sw, // sw0=audio, sw1=tilt/shake, sw2=crt, sw3=accel 7-seg, sw4=2-board auto-P2
    input wire btn_u, // cast slot 1
    input wire btn_d, // cast slot 2
    input wire btn_l, // toggle mode (menu)
    input wire btn_r, // toggle mode (menu)
    input wire btn_c, // start or restart

    // usb-hid ps/2 keyboard
    input wire ps2_clk,
    input wire ps2_data,

    // on-board adxl362 spi accelerometer
    input wire acl_miso,
    output wire acl_mosi,
    output wire acl_sclk,
    output wire acl_csn,

    // on-board mono pwm audio out
    output wire aud_pwm,
    output wire aud_sd,

    // on-board 8-digit 7-segment display
    output wire [6:0] seg, // ca..cg (active-low)
    output wire dp, // active-low decimal point
    output wire [7:0] an, // an[7:0] (active-low)

    // link 1: pmod jd <-> board 1 (slave p1) pmod ja
    input wire p1_uart_rx,
    output wire p1_uart_tx,

    // link 2: pmod ja <-> board 2 (slave p2) pmod jd
    output wire p2_uart_tx,
    input wire p2_uart_rx,

    // diagnostics, rgb status leds (ld16/ld17), and vga
    output wire [15:0] led,
    output wire led16_r,
    output wire led16_g,
    output wire led16_b,
    output wire led17_r,
    output wire led17_g,
    output wire led17_b,
    output wire vga_hs,
    output wire vga_vs,
    output wire [3:0] vga_r,
    output wire [3:0] vga_g,
    output wire [3:0] vga_b
);

    `include "game_defs.vh"

    // phase-aligned 100 MHz / 25 MHz clock and reset generation
    wire clk_100, clk_25, mmcm_locked, rst_100_n, rst_25_n;

    clk_gen_vga u_clk (
        .clk_in_100m(clk),
        .rst_n(rst_n),
        .clk_100(clk_100),
        .clk_25(clk_25),
        .locked(mmcm_locked),
        .rst_100_n(rst_100_n),
        .rst_25_n(rst_25_n)
    );

    // 2-ff synchronise slide switches into the 100 MHz domain
    (* ASYNC_REG = "TRUE" *) reg [4:0] sw_m;
    (* ASYNC_REG = "TRUE" *) reg [4:0] sw_s;
    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            sw_m <= 5'd0;
            sw_s <= 5'd0;
        end else begin
            sw_m <= sw;
            sw_s <= sw_m;
        end
    end
    wire p2_bot_en = sw_s[4];

    // dual inter-board uart (layer 1) + reliable packet links (layer 2)
    wire rx_tick, tx_tick;

    baud_gen u_baud (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .rx_tick(rx_tick),
        .tx_tick(tx_tick)
    );

    // link 1 (p1)
    wire p1_rx_sync, p1_u_tx_start, p1_u_tx_busy, p1_u_tx_done_unused;
    wire [7:0] p1_u_tx_data, p1_u_rx_data;
    wire p1_u_rx_valid, p1_u_rx_ferr;
    wire p1_pkt_tx_req, p1_pkt_tx_busy, p1_pkt_rx_valid;
    wire [7:0] p1_pkt_tx_op, p1_pkt_rx_op;
    wire [39:0] p1_pkt_tx_pay, p1_pkt_rx_pay;
    wire link_ok_p1;
    wire [7:0] link_err_p1;
    wire p1_pkt_tx_fail_unused;

    sync_2ff u_sync_p1 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .async_in(p1_uart_rx),
        .sync_out(p1_rx_sync)
    );

    uart_tx u_uart_tx_p1 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .tx_tick(tx_tick),
        .tx_start(p1_u_tx_start),
        .tx_data(p1_u_tx_data),
        .tx_busy(p1_u_tx_busy),
        .tx_done(p1_u_tx_done_unused),
        .uart_tx(p1_uart_tx)
    );

    uart_rx u_uart_rx_p1 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .rx_tick(rx_tick),
        .rx_sync(p1_rx_sync),
        .rx_data(p1_u_rx_data),
        .rx_valid(p1_u_rx_valid),
        .rx_frame_err(p1_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(INTERBYTE_TO),
        .ACK_TO(ACK_TO),
        .LINK_TO(LINK_TO)
    ) u_link_p1 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .tx_start(p1_u_tx_start),
        .tx_data(p1_u_tx_data),
        .tx_busy(p1_u_tx_busy),
        .rx_data(p1_u_rx_data),
        .rx_valid(p1_u_rx_valid),
        .rx_frame_err(p1_u_rx_ferr),
        .pkt_tx_req(p1_pkt_tx_req),
        .pkt_tx_op(p1_pkt_tx_op),
        .pkt_tx_pay(p1_pkt_tx_pay),
        .pkt_tx_busy(p1_pkt_tx_busy),
        .pkt_rx_valid(p1_pkt_rx_valid),
        .pkt_rx_op(p1_pkt_rx_op),
        .pkt_rx_pay(p1_pkt_rx_pay),
        .link_ok(link_ok_p1),
        .link_err_cnt(link_err_p1),
        .pkt_tx_fail(p1_pkt_tx_fail_unused)
    );

    // link 2 (p2)
    wire p2_rx_sync, p2_u_tx_start, p2_u_tx_busy, p2_u_tx_done_unused;
    wire [7:0] p2_u_tx_data, p2_u_rx_data;
    wire p2_u_rx_valid, p2_u_rx_ferr;
    wire p2_pkt_tx_req, p2_pkt_tx_busy, p2_pkt_rx_valid;
    wire [7:0] p2_pkt_tx_op, p2_pkt_rx_op;
    wire [39:0] p2_pkt_tx_pay, p2_pkt_rx_pay;
    wire link_ok_p2;
    wire [7:0] link_err_p2;
    wire p2_pkt_tx_fail_unused;

    sync_2ff u_sync_p2 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .async_in(p2_uart_rx),
        .sync_out(p2_rx_sync)
    );

    uart_tx u_uart_tx_p2 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .tx_tick(tx_tick),
        .tx_start(p2_u_tx_start),
        .tx_data(p2_u_tx_data),
        .tx_busy(p2_u_tx_busy),
        .tx_done(p2_u_tx_done_unused),
        .uart_tx(p2_uart_tx)
    );

    uart_rx u_uart_rx_p2 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .rx_tick(rx_tick),
        .rx_sync(p2_rx_sync),
        .rx_data(p2_u_rx_data),
        .rx_valid(p2_u_rx_valid),
        .rx_frame_err(p2_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(INTERBYTE_TO),
        .ACK_TO(ACK_TO),
        .LINK_TO(LINK_TO)
    ) u_link_p2 (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .tx_start(p2_u_tx_start),
        .tx_data(p2_u_tx_data),
        .tx_busy(p2_u_tx_busy),
        .rx_data(p2_u_rx_data),
        .rx_valid(p2_u_rx_valid),
        .rx_frame_err(p2_u_rx_ferr),
        .pkt_tx_req(p2_bot_en ? 1'b0 : p2_pkt_tx_req),
        .pkt_tx_op(p2_pkt_tx_op),
        .pkt_tx_pay(p2_pkt_tx_pay),
        .pkt_tx_busy(p2_pkt_tx_busy),
        .pkt_rx_valid(p2_pkt_rx_valid),
        .pkt_rx_op(p2_pkt_rx_op),
        .pkt_rx_pay(p2_pkt_rx_pay),
        .link_ok(link_ok_p2),
        .link_err_cnt(link_err_p2),
        .pkt_tx_fail(p2_pkt_tx_fail_unused)
    );

    // ps/2 keyboard, debounced pushbuttons, and spi accelerometer inputs
    wire [7:0] ps2_byte;
    wire ps2_valid, ps2_err;

    ps2_rx #(.BIT_TIMEOUT(PS2_BIT_TO)) u_ps2_rx (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .ps2_clk(ps2_clk),
        .ps2_data(ps2_data),
        .rx_data(ps2_byte),
        .rx_valid(ps2_valid),
        .rx_err(ps2_err)
    );

    wire ps2_up, ps2_dn, ps2_lt, ps2_rt, ps2_rot_unused;
    wire ps2_sel1, ps2_sel2, ps2_sel3_unused, ps2_tab_unused;
    wire ps2_ok, ps2_mode, ps2_esc;
    wire ps2_any_unused;
    wire [7:0] ps2_last_unused;

    ps2_key_decoder u_ps2_dec (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .scancode(ps2_byte),
        .sc_valid(ps2_valid),
        .sc_err(ps2_err),
        .key_up(ps2_up),
        .key_dn(ps2_dn),
        .key_lt(ps2_lt),
        .key_rt(ps2_rt),
        .key_rot(ps2_rot_unused),
        .key_sel1(ps2_sel1),
        .key_sel2(ps2_sel2),
        .key_sel3(ps2_sel3_unused),
        .key_tab(ps2_tab_unused),
        .key_ok(ps2_ok),
        .key_mode(ps2_mode),
        .key_esc(ps2_esc),
        .any_key_pulse(ps2_any_unused),
        .last_scancode(ps2_last_unused)
    );

    wire [4:0] btn_p;
    wire [4:0] btn_lvl;
    btn_debounce #(.DEBOUNCE_MAX(BTN_DB_MAX)) u_btns (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .btn_raw({btn_c, btn_r, btn_l, btn_d, btn_u}),
        .btn_pulse(btn_p),
        .btn_level(btn_lvl)
    );

    // simultaneous BTNL + BTNR press provides keyboardless soft-reset (Esc) on master
    wire btn_esc_now = btn_lvl[2] && btn_lvl[3];
    reg btn_esc_prev;
    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            btn_esc_prev <= 1'b0;
        end else begin
            btn_esc_prev <= btn_esc_now;
        end
    end
    wire btn_esc_pulse = btn_esc_now && !btn_esc_prev;

    wire signed [7:0] acl_x, acl_y, acl_z;
    wire acl_valid_unused;
    wire tilt_up, tilt_dn, tilt_lt, tilt_rt, shake_pulse;

    adxl362_spi u_accel (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .tilt_en(sw_s[1]),
        .acl_miso(acl_miso),
        .acl_mosi(acl_mosi),
        .acl_sclk(acl_sclk),
        .acl_csn(acl_csn),
        .acl_x(acl_x),
        .acl_y(acl_y),
        .acl_z(acl_z),
        .sample_valid(acl_valid_unused),
        .tilt_up(tilt_up),
        .tilt_dn(tilt_dn),
        .tilt_lt(tilt_lt),
        .tilt_rt(tilt_rt),
        .shake_pulse(shake_pulse)
    );

    // master game engine (layer 3, 100 MHz domain)
    wire [71:0] ships_flat;
    wire [5:0] ships_alive;
    wire [2:0] p1_hp, p2_hp;
    wire [223:0] shot_marks;
    wire [1:0] screen, turn, winner;
    wire round_limit_en;
    wire [3:0] rounds_left;
    wire p1_ready, p2_ready, freeze_p1, freeze_p2;
    wire [2:0] slot0, slot1;
    wire charge_move_cnt;
    wire [1:0] last_skill_unused;
    wire [3:0] last_skill_seq;
    wire [1:0] sonar_ttl;
    wire [3:0] sonar_p1_col, sonar_p2_col;
    wire [2:0] sonar_p1_row, sonar_p2_row;
    wire sonar_p1_det, sonar_p2_det;
    wire [3:0] aim_col;
    wire [2:0] aim_row;
    wire aim_active_unused;

    // combine ps/2 keyboard, on-board buttons, and spi tilt/shake
    // gate single-button L/R pulses against the opposite button so BTNL+BTNR Esc never glitches mode/cursor
    wire btn_l_solo = btn_p[2] && !btn_lvl[3];
    wire btn_r_solo = btn_p[3] && !btn_lvl[2];
    wire m_key_start = ps2_ok | btn_p[4];
    wire m_key_mode = ps2_mode | ps2_lt | ps2_rt | btn_l_solo | btn_r_solo | tilt_lt | tilt_rt;
    wire m_key_slot0 = ps2_sel1 | btn_p[0] | (shake_pulse && (slot0 != SKILL_EMPTY));
    wire m_key_slot1 = ps2_sel2 | btn_p[1] | (shake_pulse && (slot0 == SKILL_EMPTY) && (slot1 != SKILL_EMPTY));
    wire m_key_esc = ps2_esc | btn_esc_pulse;
    wire m_key_up = ps2_up | tilt_up;
    wire m_key_dn = ps2_dn | tilt_dn;
    wire m_key_lt = ps2_lt | btn_l_solo | tilt_lt;
    wire m_key_rt = ps2_rt | btn_r_solo | tilt_rt;

    // 2-board test mode (sw[4]=1): internal auto-P2 bot lets Master + P1 play full matches
    // without Board 2; sw[4]=0 leaves normal 3-board mode 100% untouched
    reg [15:0] bot_lfsr;
    reg [26:0] bot_cnt;
    reg [3:0] bot_col_r;
    reg [2:0] bot_row_r;
    reg bot_tile_fresh_r;
    reg bot_rx_valid;
    reg [7:0] bot_rx_op;
    reg [39:0] bot_rx_pay;

    wire [2:0] bot_col_raw = (bot_lfsr[2:0] == 3'd7)
                             ? ((bot_lfsr[5:3] == 3'd7) ? 3'd3 : bot_lfsr[5:3])
                             : bot_lfsr[2:0];
    wire [3:0] bot_col = {1'b0, bot_col_raw}; // 0..6 (P1 cols A..G)
    wire [2:0] bot_row = bot_lfsr[8:6];       // 0..7 (rows 1..8)
    wire [6:0] bot_tidx = ({1'b0, bot_row, 3'b000}) +
                          ({2'b00, bot_row, 2'b00}) +
                          ({3'b000, bot_row, 1'b0}) +
                          {3'b000, bot_col};
    wire bot_tile_fresh = (shot_marks[bot_tidx * 2 +: 2] == MARK_NONE);

    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            bot_lfsr <= 16'h5A3C;
            bot_cnt <= 27'd0;
            bot_col_r <= 4'd0;
            bot_row_r <= 3'd0;
            bot_tile_fresh_r <= 1'b1;
            bot_rx_valid <= 1'b0;
            bot_rx_op <= 8'd0;
            bot_rx_pay <= 40'd0;
        end else begin
            bot_lfsr <= {bot_lfsr[14:0], bot_lfsr[15] ^ bot_lfsr[13] ^ bot_lfsr[12] ^ bot_lfsr[10]};
            // 1-cycle pipeline register breaks the 112:1 shot_marks mux from bot_cnt control logic
            bot_col_r <= bot_col;
            bot_row_r <= bot_row;
            bot_tile_fresh_r <= bot_tile_fresh;
            bot_rx_valid <= 1'b0;

            if (!p2_bot_en) begin
                bot_cnt <= 27'd0;
            end else if ((screen == SCR_PLACEMENT) && !p2_ready) begin
                if (bot_cnt >= (P2_BOT_DELAY - 1)) begin
                    bot_cnt <= 27'd0;
                    bot_rx_valid <= 1'b1;
                    bot_rx_op <= OP_PLACE_UPD;
                    bot_rx_pay <= `PACK_PLACE_UPD(SHIP_BB, DIR_E, 1'b1, 4'd8, 3'd1);
                end else begin
                    bot_cnt <= bot_cnt + 27'd1;
                end
            end else if ((screen == SCR_BATTLE) && (turn == TURN_P2)) begin
                if ((bot_cnt >= (P2_BOT_DELAY - 1)) && (bot_tile_fresh_r || (bot_cnt >= (P2_BOT_DELAY + 255)))) begin
                    bot_cnt <= 27'd0;
                    bot_rx_valid <= 1'b1;
                    bot_rx_op <= OP_ACT_FIRE;
                    bot_rx_pay <= `PACK_ACT_FIRE(bot_col_r, bot_row_r);
                end else begin
                    bot_cnt <= bot_cnt + 27'd1;
                end
            end else begin
                bot_cnt <= 27'd0;
            end
        end
    end

    wire eff_link_ok_p2 = p2_bot_en ? 1'b1 : link_ok_p2;

    master_core #(
        .HB_PERIOD(HB_PERIOD),
        .PRNG_SEED(PRNG_SEED)
    ) u_master_core (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .key_start(m_key_start),
        .key_mode(m_key_mode),
        .key_slot0(m_key_slot0),
        .key_slot1(m_key_slot1),
        .key_esc(m_key_esc),
        .key_up(m_key_up),
        .key_dn(m_key_dn),
        .key_lt(m_key_lt),
        .key_rt(m_key_rt),
        .entropy_ext(acl_x ^ acl_y ^ acl_z),
        .link_p1_tx_req(p1_pkt_tx_req),
        .link_p1_tx_op(p1_pkt_tx_op),
        .link_p1_tx_pay(p1_pkt_tx_pay),
        .link_p1_tx_busy(p1_pkt_tx_busy),
        .link_p1_rx_valid(p1_pkt_rx_valid),
        .link_p1_rx_op(p1_pkt_rx_op),
        .link_p1_rx_pay(p1_pkt_rx_pay),
        .link_ok_p1(link_ok_p1),
        .link_p2_tx_req(p2_pkt_tx_req),
        .link_p2_tx_op(p2_pkt_tx_op),
        .link_p2_tx_pay(p2_pkt_tx_pay),
        .link_p2_tx_busy(p2_bot_en ? 1'b0 : p2_pkt_tx_busy),
        .link_p2_rx_valid(p2_bot_en ? bot_rx_valid : p2_pkt_rx_valid),
        .link_p2_rx_op(p2_bot_en ? bot_rx_op : p2_pkt_rx_op),
        .link_p2_rx_pay(p2_bot_en ? bot_rx_pay : p2_pkt_rx_pay),
        .link_ok_p2(eff_link_ok_p2),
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
        .last_skill(last_skill_unused),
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
        .aim_active(aim_active_unused)
    );

    // pwm audio sfx and 8-digit 7-segment display
    reg [1:0] prev_screen;
    reg [2:0] prev_p1_hp, prev_p2_hp;
    reg [5:0] prev_alive;
    reg [3:0] prev_sk_seq;

    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            prev_screen <= SCR_MENU;
            prev_p1_hp <= FLEET_MAX_HP;
            prev_p2_hp <= FLEET_MAX_HP;
            prev_alive <= 6'b111_111;
            prev_sk_seq <= 4'd0;
        end else begin
            prev_screen <= screen;
            prev_p1_hp <= p1_hp;
            prev_p2_hp <= p2_hp;
            prev_alive <= ships_alive;
            prev_sk_seq <= last_skill_seq;
        end
    end

    wire sfx_win = (screen == SCR_VICTORY) && (prev_screen != SCR_VICTORY);
    wire sfx_sunk = (screen == SCR_BATTLE) && ((prev_alive & ~ships_alive) != 6'd0);
    wire sfx_hit = (screen == SCR_BATTLE) && ((p1_hp < prev_p1_hp) || (p2_hp < prev_p2_hp));
    // trigger miss sfx from SHOT_RES broadcast so misses while frozen still play (including single-link fallback)
    wire sfx_miss = (p1_pkt_tx_req && (p1_pkt_tx_op == OP_SHOT_RES) && (`SHOT_RESULT(p1_pkt_tx_pay) == SHOT_MISS)) ||
                    (!link_ok_p1 && p2_pkt_tx_req && (p2_pkt_tx_op == OP_SHOT_RES) && (`SHOT_RESULT(p2_pkt_tx_pay) == SHOT_MISS));
    wire sfx_skill = (last_skill_seq != prev_sk_seq);
    wire sfx_jam = (screen == SCR_MENU) && m_key_start && !(link_ok_p1 && eff_link_ok_p2);
    wire sfx_click = (m_key_start && !sfx_jam) |
                     ((screen == SCR_MENU) && m_key_mode) |
                     ((screen == SCR_BATTLE) && (m_key_up | m_key_dn | m_key_lt | m_key_rt)) |
                     m_key_esc;

    // 0.25 s impact flash timer for vga border and rgb ld16
    reg [24:0] hit_flash_cnt;
    always @(posedge clk_100) begin
        if (!rst_100_n) begin
            hit_flash_cnt <= 25'd0;
        end else if (sfx_hit || sfx_sunk) begin
            hit_flash_cnt <= 25'd25_000_000;
        end else if (hit_flash_cnt != 25'd0) begin
            hit_flash_cnt <= hit_flash_cnt - 25'd1;
        end
    end
    wire hit_flash = (hit_flash_cnt != 25'd0);

    audio_sfx u_audio (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .audio_en(sw_s[0]),
        .sfx_click(sfx_click),
        .sfx_miss(sfx_miss),
        .sfx_hit(sfx_hit),
        .sfx_sunk(sfx_sunk),
        .sfx_skill(sfx_skill),
        .sfx_win(sfx_win),
        .sfx_jam(sfx_jam),
        .aud_pwm(aud_pwm),
        .aud_sd(aud_sd)
    );

    rgb_status_leds #(
        .VIEW_MASTER(1'b1),
        .IS_P2(1'b0)
    ) u_rgb_leds (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .screen(screen),
        .turn(turn),
        .link_ok(link_ok_p1 && eff_link_ok_p2),
        .ready_ok(p1_ready && p2_ready),
        .frozen(freeze_p1 || freeze_p2),
        .skill_active((slot0 != SKILL_EMPTY) || (slot1 != SKILL_EMPTY)),
        .alert_flash(hit_flash),
        .led16_r(led16_r),
        .led16_g(led16_g),
        .led16_b(led16_b),
        .led17_r(led17_r),
        .led17_g(led17_g),
        .led17_b(led17_b)
    );

    seven_seg_mux #(
        .VIEW_MASTER(1'b1),
        .IS_P2(1'b0)
    ) u_7seg (
        .clk(clk_100),
        .rst_n(rst_100_n),
        .telem_mode(sw_s[3]),
        .screen(screen),
        .winner(winner),
        .round_limit_en(round_limit_en),
        .rounds_left(rounds_left),
        .p1_hp(p1_hp),
        .p2_hp(p2_hp),
        .sel_ship(SHIP_BB),
        .local_ready(1'b0),
        .aim_col(4'd0),
        .aim_row(3'd0),
        .acl_x(acl_x),
        .acl_y(acl_y),
        .seg(seg),
        .dp(dp),
        .an(an)
    );

    // global god-eye 640x480 @ 60 Hz vga renderer (25 MHz domain)
    wire [9:0] pix_x, pix_y;
    wire video_active, frame_tick_unused, hsync_raw, vsync_raw;
    wire sonar_on = (sonar_ttl != 2'd0);

    vga_timing u_vga_timing (
        .clk_pix(clk_25),
        .rst_n(rst_25_n),
        .pix_x(pix_x),
        .pix_y(pix_y),
        .video_active(video_active),
        .frame_tick(frame_tick_unused),
        .hsync(hsync_raw),
        .vsync(vsync_raw)
    );

    vga_renderer #(
        .VIEW_MASTER(1'b1),
        .IS_P2(1'b0)
    ) u_vga_render (
        .clk_pix(clk_25),
        .rst_n(rst_25_n),
        .pix_x(pix_x),
        .pix_y(pix_y),
        .video_active(video_active),
        .hsync_in(hsync_raw),
        .vsync_in(vsync_raw),
        .ships_flat(ships_flat),
        .ships_alive(ships_alive),
        .ships_visible(6'b111_111), // global view shows all ships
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
        .p1_hp(p1_hp),
        .p2_hp(p2_hp),
        .slot0(slot0),
        .slot1(slot1),
        .charge_move_cnt(charge_move_cnt),
        .sonar_ttl(sonar_ttl),
        .sonar_p1_valid(sonar_on),
        .sonar_p1_col(sonar_p1_col),
        .sonar_p1_row(sonar_p1_row),
        .sonar_p1_det(sonar_p1_det),
        .sonar_p2_valid(sonar_on),
        .sonar_p2_col(sonar_p2_col),
        .sonar_p2_row(sonar_p2_row),
        .sonar_p2_det(sonar_p2_det),
        .sel_ship(SHIP_BB),
        .local_ready(1'b0),
        .aim_col(aim_col),
        .aim_row(aim_row),
        .banner_active(1'b0),
        .banner_skill(LAST_SHOVE),
        .link_ok_p1(link_ok_p1),
        .link_ok_p2(eff_link_ok_p2),
        .crt_mode(sw_s[2]),
        .easter_egg(sw_s[3]),
        .place_err_flash(1'b0),
        .hit_flash(hit_flash),
        .vga_hs(vga_hs),
        .vga_vs(vga_vs),
        .vga_r(vga_r),
        .vga_g(vga_g),
        .vga_b(vga_b)
    );

    // board diagnostic leds
    assign led[0] = link_ok_p1;
    assign led[1] = eff_link_ok_p2;
    assign led[2] = mmcm_locked;
    assign led[3] = round_limit_en;
    assign led[5:4] = screen;
    assign led[7:6] = turn;
    assign led[11:8] = link_err_p1[3:0];
    assign led[15:12] = link_err_p2[3:0];

endmodule

`default_nettype wire
