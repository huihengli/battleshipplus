`timescale 1ns / 1ps

// testbench: tb_peripherals
// author:    Huiheng (5697826), Kuku Dompreh (5707231)
// purpose:   checks adxl362_spi, audio_sfx, rgb_status_leds, seven_seg_mux,
//            and btn_debounce using a simple behavioural SPI slave model

module tb_peripherals;

    `include "game_defs.vh"

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk; // 100 MHz

    integer err_cnt = 0;

    // adxl362 SPI master and behavioural mode-0 slave model
    reg tilt_en = 1'b1;
    reg acl_miso = 1'b0;
    wire acl_mosi, acl_sclk, acl_csn;
    wire signed [7:0] acl_x, acl_y, acl_z;
    wire sample_valid, tilt_up, tilt_dn, tilt_lt, tilt_rt, shake_pulse;

    adxl362_spi #(
        .CLK_HALF_DIV(4),
        .POLL_CYCLES(40),
        .MOVE_COOLDN(20),
        .SHAKE_COOLDN(20),
        .WARMUP_SAMPLES(3)
    ) u_spi (
        .clk(clk),
        .rst_n(rst_n),
        .tilt_en(tilt_en),
        .acl_miso(acl_miso),
        .acl_mosi(acl_mosi),
        .acl_sclk(acl_sclk),
        .acl_csn(acl_csn),
        .acl_x(acl_x),
        .acl_y(acl_y),
        .acl_z(acl_z),
        .sample_valid(sample_valid),
        .tilt_up(tilt_up),
        .tilt_dn(tilt_dn),
        .tilt_lt(tilt_lt),
        .tilt_rt(tilt_rt),
        .shake_pulse(shake_pulse)
    );

    reg [7:0] slave_x = 8'sd0;
    reg [7:0] slave_y = 8'sd0;
    reg [7:0] slave_z = 8'sd64;
    reg [7:0] slave_powerctl = 8'h00;

    reg [7:0] slv_rx_byte;
    reg [2:0] slv_bit_cnt;
    reg [2:0] slv_byte_cnt;
    reg [7:0] slv_cmd, slv_addr;
    reg [7:0] slv_tx_shift;

    // reset slave bit/byte tracking whenever chip select asserts
    always @(negedge acl_csn) begin
        slv_bit_cnt <= 3'd0;
        slv_byte_cnt <= 3'd0;
        slv_tx_shift <= 8'h00;
        acl_miso <= 1'b0;
    end

    // latch MOSI on rising SCLK and capture command, address, and POWER_CTL write
    always @(posedge acl_sclk) begin
        if (!acl_csn) begin
            slv_rx_byte <= {slv_rx_byte[6:0], acl_mosi};
            if (slv_bit_cnt == 3'd7) begin
                slv_bit_cnt <= 3'd0;
                if (slv_byte_cnt == 3'd0) begin
                    slv_cmd <= {slv_rx_byte[6:0], acl_mosi};
                end else if (slv_byte_cnt == 3'd1) begin
                    slv_addr <= {slv_rx_byte[6:0], acl_mosi};
                end else if ((slv_byte_cnt == 3'd2) && (slv_cmd == 8'h0A) && (slv_addr == 8'h2D)) begin
                    slave_powerctl <= {slv_rx_byte[6:0], acl_mosi};
                end
                slv_byte_cnt <= slv_byte_cnt + 3'd1;
            end else begin
                slv_bit_cnt <= slv_bit_cnt + 3'd1;
            end
        end
    end

    // shift out X/Y/Z burst data on falling SCLK for mode-0 sampling
    always @(negedge acl_sclk) begin
        if (!acl_csn) begin
            if (slv_bit_cnt == 3'd0) begin
                if (slv_cmd == 8'h0B && slv_addr == 8'h08) begin
                    case (slv_byte_cnt)
                        3'd2: begin
                            slv_tx_shift <= slave_x;
                            acl_miso <= slave_x[7];
                        end
                        3'd3: begin
                            slv_tx_shift <= slave_y;
                            acl_miso <= slave_y[7];
                        end
                        3'd4: begin
                            slv_tx_shift <= slave_z;
                            acl_miso <= slave_z[7];
                        end
                        default: begin
                            slv_tx_shift <= 8'h00;
                            acl_miso <= 1'b0;
                        end
                    endcase
                end else begin
                    acl_miso <= 1'b0;
                end
            end else begin
                slv_tx_shift <= {slv_tx_shift[6:0], 1'b0};
                acl_miso <= slv_tx_shift[6];
            end
        end
    end

    // audio PWM, RGB LEDs, 7-seg mux, and button debouncer instances
    reg audio_en = 1'b0;
    reg sfx_hit = 1'b0;
    reg sfx_jam = 1'b0;
    wire aud_pwm, aud_sd;
    // leave aud_pwm un-pulled so we can directly verify open-drain 1'bz / 1'b0 drive (never 1'b1)

    audio_sfx #(.TICK_DIV(10), .NOISE_DIV(4)) u_aud (
        .clk(clk),
        .rst_n(rst_n),
        .audio_en(audio_en),
        .sfx_click(1'b0),
        .sfx_miss(1'b0),
        .sfx_hit(sfx_hit),
        .sfx_sunk(1'b0),
        .sfx_skill(1'b0),
        .sfx_win(1'b0),
        .sfx_jam(sfx_jam),
        .aud_pwm(aud_pwm),
        .aud_sd(aud_sd)
    );

    reg [1:0] rgb_scr = SCR_PLACEMENT;
    reg [1:0] rgb_turn = TURN_P1;
    reg rgb_rdy = 1'b1;
    reg rgb_alrt = 1'b0;
    wire rgb16_r, rgb16_g, rgb16_b;
    wire rgb17_r, rgb17_g, rgb17_b;

    rgb_status_leds #(
        .VIEW_MASTER(1'b0),
        .IS_P2(1'b0),
        .PWM_DUTY(8),
        .BLINK_BIT(2)
    ) u_rgb (
        .clk(clk),
        .rst_n(rst_n),
        .screen(rgb_scr),
        .turn(rgb_turn),
        .link_ok(1'b1),
        .ready_ok(rgb_rdy),
        .frozen(1'b0),
        .skill_active(1'b1),
        .alert_flash(rgb_alrt),
        .led16_r(rgb16_r),
        .led16_g(rgb16_g),
        .led16_b(rgb16_b),
        .led17_r(rgb17_r),
        .led17_g(rgb17_g),
        .led17_b(rgb17_b)
    );

    reg seg_telem_mode = 1'b0;
    wire [6:0] seg;
    wire dp;
    wire [7:0] an;

    seven_seg_mux #(.VIEW_MASTER(1'b1), .IS_P2(1'b0)) u_7seg (
        .clk(clk),
        .rst_n(rst_n),
        .telem_mode(seg_telem_mode),
        .screen(SCR_BATTLE),
        .winner(WIN_NONE),
        .round_limit_en(1'b1),
        .rounds_left(4'd12),
        .p1_hp(3'd5),
        .p2_hp(3'd4),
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

    reg [4:0] btn_raw = 5'd0;
    wire [4:0] btn_pulse, btn_level;

    btn_debounce #(.DEBOUNCE_MAX(8)) u_db (
        .clk(clk),
        .rst_n(rst_n),
        .btn_raw(btn_raw),
        .btn_pulse(btn_pulse),
        .btn_level(btn_level)
    );

    integer tilt_rt_cnt = 0;
    integer shake_cnt = 0;
    integer pwm_hi_cnt = 0;
    integer pwm_bad_hi_cnt = 0;
    integer db_p_cnt = 0;

    always @(posedge clk) begin
        if (tilt_rt) tilt_rt_cnt = tilt_rt_cnt + 1;
        if (shake_pulse) shake_cnt = shake_cnt + 1;
        if (aud_pwm === 1'bz) pwm_hi_cnt = pwm_hi_cnt + 1;
        if (aud_pwm === 1'b1) pwm_bad_hi_cnt = pwm_bad_hi_cnt + 1;
        if (btn_pulse[0]) db_p_cnt = db_p_cnt + 1;
    end

    initial begin
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // T1: ADXL362 power-up warmup (z=0 -> +64) must NOT trigger a false shake_pulse
        slave_x = 8'sd0;
        slave_y = 8'sd0;
        slave_z = 8'sd0;
        @(posedge sample_valid);
        slave_x = 8'sd2;
        slave_y = -8'sd1;
        slave_z = 8'sd64;
        @(posedge sample_valid); // sample 2 (warmup)
        @(posedge sample_valid); // sample 3 (warmup complete)
        @(posedge clk);
        if (slave_powerctl !== 8'h02) begin
            $display("ERR: ADXL362 POWER_CTL expected 0x02, got 0x%02h", slave_powerctl);
            err_cnt = err_cnt + 1;
        end
        if (acl_x !== 8'sd2 || acl_y !== -8'sd1 || acl_z !== 8'sd64) begin
            $display("ERR: ADXL362 burst read mismatch: x=%0d y=%0d z=%0d", acl_x, acl_y, acl_z);
            err_cnt = err_cnt + 1;
        end
        if (shake_cnt != 0) begin
            $display("ERR: ADXL362 power-up z=0->64 jump caused false shake_pulse (cnt=%0d)", shake_cnt);
            err_cnt = err_cnt + 1;
        end

        // T2: gradual PCB-aligned tilt right (y=-20 -> -40 < NEG_TILT_TH=-34; delta=20 < SHAKE_TH=52)
        slave_x = 8'sd0;
        slave_y = -8'sd20;
        slave_z = 8'sd64;
        @(posedge sample_valid);
        slave_y = -8'sd40;
        @(posedge sample_valid);
        repeat (3) @(posedge clk);
        if (tilt_rt_cnt == 0 || shake_cnt != 0) begin
            $display("ERR: Expected tilt_rt pulse without false shake on right tilt (tilt_rt=%0d shake=%0d)", tilt_rt_cnt, shake_cnt);
            err_cnt = err_cnt + 1;
        end

        // return level to re-arm hysteresis before shake check
        slave_x = 8'sd0;
        slave_y = 8'sd0;
        slave_z = 8'sd64;
        @(posedge sample_valid);

        // T3: sudden acceleration jump (delta = 40+20 = 60 >= SHAKE_TH=52) should fire shake_pulse
        slave_x = -8'sd40;
        slave_y = 8'sd20;
        slave_z = 8'sd64;
        @(posedge sample_valid);
        repeat (3) @(posedge clk);
        if (shake_cnt == 0) begin
            $display("ERR: Expected shake_pulse on high acceleration delta");
            err_cnt = err_cnt + 1;
        end

        // T4: audio mute check vs active PWM output
        audio_en = 1'b0;
        sfx_hit = 1'b1;
        @(posedge clk);
        sfx_hit = 1'b0;
        repeat (20) @(posedge clk);
        if (aud_sd !== 1'b0 || pwm_hi_cnt != 0) begin
            $display("ERR: Audio not muted when audio_en=0");
            err_cnt = err_cnt + 1;
        end

        audio_en = 1'b1;
        sfx_hit = 1'b1;
        @(posedge clk);
        sfx_hit = 1'b0;
        repeat (80) @(posedge clk);
        if (aud_sd !== 1'b1 || pwm_hi_cnt == 0 || pwm_bad_hi_cnt != 0) begin
            $display("ERR: Expected open-drain 1'bz PWM pulses (never 1'b1): sd=%b z_cnt=%0d bad_1=%0d",
                     aud_sd, pwm_hi_cnt, pwm_bad_hi_cnt);
            err_cnt = err_cnt + 1;
        end

        // T5: 7-seg anode should be active-low one-hot with no X bits in both normal and telemetry modes
        if (^an === 1'bx || (^seg === 1'bx) || ($countones(8'(~an)) != 1)) begin
            $display("ERR: 7-seg anode not active-low one-hot: an=%b seg=%b", an, seg);
            err_cnt = err_cnt + 1;
        end
        seg_telem_mode = 1'b1;
        repeat (4) @(posedge clk);
        if (^an === 1'bx || (^seg === 1'bx) || ($countones(8'(~an)) != 1)) begin
            $display("ERR: 7-seg telemetry mode invalid: an=%b seg=%b", an, seg);
            err_cnt = err_cnt + 1;
        end

        // T6: debouncer ignores 3-cycle glitch and pulses once on a stable press
        btn_raw = 5'b00001;
        repeat (3) @(posedge clk);
        btn_raw = 5'b00000;
        repeat (12) @(posedge clk);
        if (db_p_cnt != 0) begin
            $display("ERR: Debouncer failed to reject short bounce");
            err_cnt = err_cnt + 1;
        end

        btn_raw = 5'b00001;
        repeat (15) @(posedge clk);
        if (db_p_cnt != 1 || btn_level[0] !== 1'b1) begin
            $display("ERR: Debouncer failed on clean press: cnt=%0d lvl=%b", db_p_cnt, btn_level);
            err_cnt = err_cnt + 1;
        end

        // T7: RGB LEDs (LD16 green when ready, red on alert; LD17 purple when skill active)
        rgb_scr = SCR_PLACEMENT;
        rgb_rdy = 1'b1;
        rgb_alrt = 1'b0;
        @(posedge clk);
        #1;
        if (rgb16_g !== 1'b1 || rgb16_r !== 1'b0 || rgb17_r !== 1'b1 || rgb17_b !== 1'b1) begin
            $display("ERR: RGB LEDs mismatch in READY+SKILL: 16=%b%b%b 17=%b%b%b",
                     rgb16_r, rgb16_g, rgb16_b, rgb17_r, rgb17_g, rgb17_b);
            err_cnt = err_cnt + 1;
        end

        rgb_alrt = 1'b1;
        @(posedge clk);
        #1;
        if (rgb16_r !== 1'b1 || rgb16_g !== 1'b0) begin
            $display("ERR: RGB LD16 did not flash red on alert_flash");
            err_cnt = err_cnt + 1;
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_peripherals (0 errors)");
        end else begin
            $fatal(1, "FAIL: tb_peripherals (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule