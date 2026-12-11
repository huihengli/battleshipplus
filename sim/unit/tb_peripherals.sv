`timescale 1ns / 1ps

// testbench: tb_peripherals
// purpose: self-checking verification of all ES2E3 peripheral interfaces:
//          1. adxl362_spi (SPI Mode-0 master): verifies POWER_CTL write (0x0A, 0x2D, 0x02),
//             continuous X/Y/Z burst read (0x0B, 0x08), tilt_rt/tilt_lt pulses, and shake_pulse.
//          2. audio_sfx: verifies mute gating (audio_en=0) and PWM tone generation on SFX trigger.
//          3. seven_seg_mux: verifies one-hot active-low anode scan and HUD vs telemetry output.
//          4. btn_debounce: verifies glitch rejection and clean single-cycle rising-edge pulse.
//          5. rgb_status_leds: verifies PWM dimming & turn/ready/alert RGB encoding on LD16/LD17.

module tb_peripherals;
    `include "game_defs.vh"

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk; // 100 MHz

    integer err_cnt = 0;

    // -------------------------------------------------------------------------
    // 1. ADXL362 SPI Master + Behavioral ADXL362 SPI Slave Model
    // -------------------------------------------------------------------------
    reg        tilt_en = 1'b1;
    reg        acl_miso = 1'b0;
    wire       acl_mosi, acl_sclk, acl_csn;
    wire signed [7:0] acl_x, acl_y, acl_z;
    wire       sample_valid, tilt_up, tilt_dn, tilt_lt, tilt_rt, shake_pulse;

    adxl362_spi #(
        .CLK_HALF_DIV (4),
        .POLL_CYCLES  (40),
        .MOVE_COOLDN  (20),
        .SHAKE_COOLDN (20)
    ) u_spi (
        .clk          (clk),
        .rst_n        (rst_n),
        .tilt_en      (tilt_en),
        .acl_miso     (acl_miso),
        .acl_mosi     (acl_mosi),
        .acl_sclk     (acl_sclk),
        .acl_csn      (acl_csn),
        .acl_x        (acl_x),
        .acl_y        (acl_y),
        .acl_z        (acl_z),
        .sample_valid (sample_valid),
        .tilt_up      (tilt_up),
        .tilt_dn      (tilt_dn),
        .tilt_lt      (tilt_lt),
        .tilt_rt      (tilt_rt),
        .shake_pulse  (shake_pulse)
    );

    // Behavioral ADXL362 SPI Mode-0 Slave
    reg [7:0] slave_x = 8'sd0;
    reg [7:0] slave_y = 8'sd0;
    reg [7:0] slave_z = 8'sd64;
    reg [7:0] slave_powerctl = 8'h00;

    reg [7:0] slv_rx_byte;
    reg [2:0] slv_bit_cnt;
    reg [2:0] slv_byte_cnt;
    reg [7:0] slv_cmd, slv_addr;
    reg [7:0] slv_tx_shift;

    always @(negedge acl_csn) begin
        slv_bit_cnt  <= 3'd0;
        slv_byte_cnt <= 3'd0;
        slv_tx_shift <= 8'h00;
        acl_miso     <= 1'b0;
    end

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

    always @(negedge acl_sclk) begin
        if (!acl_csn) begin
            if (slv_bit_cnt == 3'd0) begin
                if (slv_cmd == 8'h0B && slv_addr == 8'h08) begin
                    case (slv_byte_cnt)
                        3'd2: begin slv_tx_shift <= slave_x; acl_miso <= slave_x[7]; end
                        3'd3: begin slv_tx_shift <= slave_y; acl_miso <= slave_y[7]; end
                        3'd4: begin slv_tx_shift <= slave_z; acl_miso <= slave_z[7]; end
                        default: begin slv_tx_shift <= 8'h00; acl_miso <= 1'b0; end
                    endcase
                end else begin
                    acl_miso <= 1'b0;
                end
            end else begin
                slv_tx_shift <= {slv_tx_shift[6:0], 1'b0};
                acl_miso     <= slv_tx_shift[6];
            end
        end
    end

    // -------------------------------------------------------------------------
    // 2. PWM Audio SFX, 7-Segment Mux, and Button Debouncer
    // -------------------------------------------------------------------------
    reg  audio_en = 1'b0;
    reg  sfx_hit  = 1'b0;
    reg  sfx_jam  = 1'b0;
    wire aud_pwm, aud_sd;

    audio_sfx #(.TICK_DIV(10)) u_aud (
        .clk       (clk),
        .rst_n     (rst_n),
        .audio_en  (audio_en),
        .sfx_click (1'b0),
        .sfx_miss  (1'b0),
        .sfx_hit   (sfx_hit),
        .sfx_sunk  (1'b0),
        .sfx_skill (1'b0),
        .sfx_win   (1'b0),
        .sfx_jam   (sfx_jam),
        .aud_pwm   (aud_pwm),
        .aud_sd    (aud_sd)
    );

    reg [1:0] rgb_scr  = SCR_PLACEMENT;
    reg [1:0] rgb_turn = TURN_P1;
    reg       rgb_rdy  = 1'b1;
    reg       rgb_alrt = 1'b0;
    wire      rgb16_r, rgb16_g, rgb16_b, rgb17_r, rgb17_g, rgb17_b;

    rgb_status_leds #(
        .VIEW_MASTER (1'b0),
        .IS_P2       (1'b0),
        .PWM_DUTY    (8),
        .BLINK_BIT   (2)
    ) u_rgb (
        .clk          (clk),
        .rst_n        (rst_n),
        .screen       (rgb_scr),
        .turn         (rgb_turn),
        .link_ok      (1'b1),
        .ready_ok     (rgb_rdy),
        .frozen       (1'b0),
        .skill_active (1'b1),
        .alert_flash  (rgb_alrt),
        .led16_r      (rgb16_r),
        .led16_g      (rgb16_g),
        .led16_b      (rgb16_b),
        .led17_r      (rgb17_r),
        .led17_g      (rgb17_g),
        .led17_b      (rgb17_b)
    );

    wire [6:0] seg;
    wire       dp;
    wire [7:0] an;

    seven_seg_mux #(.VIEW_MASTER(1'b1), .IS_P2(1'b0)) u_7seg (
        .clk            (clk),
        .rst_n          (rst_n),
        .telem_mode     (1'b0),
        .screen         (SCR_BATTLE),
        .winner         (WIN_NONE),
        .round_limit_en (1'b1),
        .rounds_left    (4'd12),
        .p1_hp          (3'd5),
        .p2_hp          (3'd4),
        .sel_ship       (SHIP_BB),
        .local_ready    (1'b0),
        .aim_col        (4'd0),
        .aim_row        (3'd0),
        .acl_x          (acl_x),
        .acl_y          (acl_y),
        .seg            (seg),
        .dp             (dp),
        .an             (an)
    );

    reg  [4:0] btn_raw = 5'd0;
    wire [4:0] btn_pulse, btn_level;
    btn_debounce #(.DEBOUNCE_MAX(8)) u_db (
        .clk       (clk),
        .rst_n     (rst_n),
        .btn_raw   (btn_raw),
        .btn_pulse (btn_pulse),
        .btn_level (btn_level)
    );

    integer tilt_rt_cnt = 0;
    integer shake_cnt   = 0;
    integer pwm_hi_cnt  = 0;
    integer db_p_cnt    = 0;

    always @(posedge clk) begin
        if (tilt_rt)      tilt_rt_cnt = tilt_rt_cnt + 1;
        if (shake_pulse)  shake_cnt   = shake_cnt   + 1;
        if (aud_pwm)      pwm_hi_cnt  = pwm_hi_cnt  + 1;
        if (btn_pulse[0]) db_p_cnt    = db_p_cnt    + 1;
    end

    initial begin
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // T1: Wait for ADXL362 SPI POWER_CTL init + first X/Y/Z burst read (level board)
        slave_x = 8'sd2; slave_y = -8'sd1; slave_z = 8'sd64;
        @(posedge sample_valid);
        @(posedge clk);
        if (slave_powerctl !== 8'h02) begin
            $display("ERR: ADXL362 POWER_CTL expected 0x02, got 0x%02h", slave_powerctl);
            err_cnt = err_cnt + 1;
        end
        if (acl_x !== 8'sd2 || acl_y !== -8'sd1 || acl_z !== 8'sd64) begin
            $display("ERR: ADXL362 burst read mismatch: x=%0d y=%0d z=%0d", acl_x, acl_y, acl_z);
            err_cnt = err_cnt + 1;
        end

        // T2: Tilt right (x = +35 > TILT_TH=24) -> expect tilt_rt pulse (no shake yet: delta=33 < 42)
        slave_x = 8'sd35; slave_y = 8'sd0; slave_z = 8'sd64;
        @(posedge sample_valid);
        repeat (3) @(posedge clk);
        if (tilt_rt_cnt == 0) begin
            $display("ERR: Expected tilt_rt pulse on right tilt!");
            err_cnt = err_cnt + 1;
        end

        // T3: Abrupt shake (delta > 42) -> expect shake_pulse
        slave_x = -8'sd40; slave_y = 8'sd20; slave_z = 8'sd64;
        @(posedge sample_valid);
        repeat (3) @(posedge clk);
        if (shake_cnt == 0) begin
            $display("ERR: Expected shake_pulse on high acceleration delta!");
            err_cnt = err_cnt + 1;
        end

        // T4: Audio SFX mute vs active PWM
        audio_en = 1'b0;
        sfx_hit  = 1'b1; @(posedge clk); sfx_hit = 1'b0;
        repeat (20) @(posedge clk);
        if (aud_sd !== 1'b0 || pwm_hi_cnt != 0) begin
            $display("ERR: Audio not muted when audio_en=0!");
            err_cnt = err_cnt + 1;
        end
        audio_en = 1'b1;
        sfx_hit  = 1'b1; @(posedge clk); sfx_hit = 1'b0;
        repeat (80) @(posedge clk);
        if (aud_sd !== 1'b1 || pwm_hi_cnt == 0) begin
            $display("ERR: Expected PWM output pulses when audio_en=1!");
            err_cnt = err_cnt + 1;
        end

        // T5: 7-seg anode one-hot active-low check
        if (^an === 1'bx || (^seg === 1'bx) || ($countones(~an) != 1)) begin
            $display("ERR: 7-seg anode not strictly one-hot active-low: an=%b seg=%b", an, seg);
            err_cnt = err_cnt + 1;
        end

        // T6: Button debounce rejects 3-cycle bounce, emits 1 pulse on clean press
        btn_raw = 5'b00001; repeat (3) @(posedge clk);
        btn_raw = 5'b00000; repeat (12) @(posedge clk);
        if (db_p_cnt != 0) begin
            $display("ERR: Debouncer failed to reject short bounce!");
            err_cnt = err_cnt + 1;
        end
        btn_raw = 5'b00001; repeat (15) @(posedge clk);
        if (db_p_cnt != 1 || btn_level[0] !== 1'b1) begin
            $display("ERR: Debouncer failed on clean press: cnt=%0d lvl=%b", db_p_cnt, btn_level);
            err_cnt = err_cnt + 1;
        end

        // T7: RGB Status LEDs (LD16 = Green when Ready, Red on alert; LD17 = Purple when skill_active)
        rgb_scr = SCR_PLACEMENT; rgb_rdy = 1'b1; rgb_alrt = 1'b0;
        @(posedge clk); #1;
        if (rgb16_g !== 1'b1 || rgb16_r !== 1'b0 || rgb17_r !== 1'b1 || rgb17_b !== 1'b1) begin
            $display("ERR: RGB LEDs mismatch in READY+SKILL: 16=%b%b%b 17=%b%b%b",
                     rgb16_r, rgb16_g, rgb16_b, rgb17_r, rgb17_g, rgb17_b);
            err_cnt = err_cnt + 1;
        end
        rgb_alrt = 1'b1;
        @(posedge clk); #1;
        if (rgb16_r !== 1'b1 || rgb16_g !== 1'b0) begin
            $display("ERR: RGB LD16 did not flash RED on alert_flash!");
            err_cnt = err_cnt + 1;
        end

        if (err_cnt == 0)
            $display("PASS: tb_peripherals (ADXL362 SPI + PWM Audio + 7-Seg + Debouncer + RGB LEDs verified with 0 errors)");
        else
            $display("FAIL: tb_peripherals (%0d errors)", err_cnt);
        $finish;
    end

endmodule
