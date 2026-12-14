`timescale 1ns / 1ps

// testbench: tb_top_3board
// author:    Kuku Dompreh (5707231), Huiheng (5697826), Antoine (5588504)
// purpose:   3-board top-level integration smoke test (master + p1/p2 slaves) with mmcm, ps/2, uart, and vga;
//            compile with vivado unisims_ver and glbl: xelab -L unisims_ver tb_top_3board glbl -s sim_top

module tb_top_3board;

    `include "game_defs.vh"

    localparam int SIM_IB_TO = 25_000;
    localparam int SIM_ACK_TO = 250_000;
    localparam int SIM_LINK_TO = 1_000_000;
    localparam int SIM_HB_PERIOD = 200_000;
    localparam int SIM_KA_PERIOD = 250_000;
    localparam int SIM_BANNER_CYCLES = 500_000;
    localparam int SIM_PS2_TO = 2_000;
    localparam int PS2_HALF_NS = 1_000;

    // 3 separate 100 mhz board clocks (nominal for mmcm sim)
    logic clk_m = 1'b0;
    logic clk_s1 = 1'b0;
    logic clk_s2 = 1'b0;
    logic rst_n;

    always #5.00 clk_m = ~clk_m;
    always #5.00 clk_s1 = ~clk_s1;
    always #5.00 clk_s2 = ~clk_s2;

    // pmod uart wires
    wire m_p1_tx, s1_tx;
    wire m_p2_tx, s2_tx;

    // ps/2 pins
    logic m_ps2_clk = 1'b1;
    logic m_ps2_data = 1'b1;
    logic s1_ps2_clk = 1'b1;
    logic s1_ps2_data = 1'b1;
    logic s2_ps2_clk = 1'b1;
    logic s2_ps2_data = 1'b1;

    // board leds, 7-seg, audio, spi and vga signals
    wire [15:0] m_led, s1_led, s2_led;
    wire m_hs, m_vs, s1_hs, s1_vs, s2_hs, s2_vs;
    wire [3:0] m_r, m_g, m_b, s1_r, s1_g, s1_b, s2_r, s2_g, s2_b;
    wire m_mosi, m_sclk, m_csn, m_aud_pwm, m_aud_sd, m_dp;
    wire s1_mosi, s1_sclk, s1_csn, s1_aud_pwm, s1_aud_sd, s1_dp;
    wire s2_mosi, s2_sclk, s2_csn, s2_aud_pwm, s2_aud_sd, s2_dp;
    wire [6:0] m_seg, s1_seg, s2_seg;
    wire [7:0] m_an, s1_an, s2_an;

    logic [4:0] m_sw = 5'b00000;
    logic m_btn_l = 1'b0;
    logic m_btn_r = 1'b0;

    top_board_master #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO),
        .HB_PERIOD(SIM_HB_PERIOD),
        .PS2_BIT_TO(SIM_PS2_TO),
        .BTN_DB_MAX(16),
        .PRNG_SEED(32'hFACE_B00C)
    ) u_board_master (
        .clk(clk_m),
        .rst_n(rst_n),
        .sw(m_sw),
        .btn_u(1'b0),
        .btn_d(1'b0),
        .btn_l(m_btn_l),
        .btn_r(m_btn_r),
        .btn_c(1'b0),
        .ps2_clk(m_ps2_clk),
        .ps2_data(m_ps2_data),
        .acl_miso(1'b0),
        .acl_mosi(m_mosi),
        .acl_sclk(m_sclk),
        .acl_csn(m_csn),
        .aud_pwm(m_aud_pwm),
        .aud_sd(m_aud_sd),
        .seg(m_seg),
        .dp(m_dp),
        .an(m_an),
        .p1_uart_rx(s1_tx),
        .p1_uart_tx(m_p1_tx),
        .p2_uart_tx(m_p2_tx),
        .p2_uart_rx(s2_tx),
        .led(m_led),
        .led16_r(),
        .led16_g(),
        .led16_b(),
        .led17_r(),
        .led17_g(),
        .led17_b(),
        .vga_hs(m_hs),
        .vga_vs(m_vs),
        .vga_r(m_r),
        .vga_g(m_g),
        .vga_b(m_b)
    );

    top_board_slave #(
        .IS_P2(1'b0),
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO),
        .KA_PERIOD(SIM_KA_PERIOD),
        .BANNER_CYCLES(SIM_BANNER_CYCLES),
        .PS2_BIT_TO(SIM_PS2_TO)
    ) u_board_p1 (
        .clk(clk_s1),
        .rst_n(rst_n),
        .sw(6'b000000),
        .btn_u(1'b0),
        .btn_d(1'b0),
        .btn_l(1'b0),
        .btn_r(1'b0),
        .btn_c(1'b0),
        .ps2_clk(s1_ps2_clk),
        .ps2_data(s1_ps2_data),
        .acl_miso(1'b0),
        .acl_mosi(s1_mosi),
        .acl_sclk(s1_sclk),
        .acl_csn(s1_csn),
        .aud_pwm(s1_aud_pwm),
        .aud_sd(s1_aud_sd),
        .seg(s1_seg),
        .dp(s1_dp),
        .an(s1_an),
        .uart_tx(s1_tx),
        .uart_rx(m_p1_tx),
        .led(s1_led),
        .led16_r(),
        .led16_g(),
        .led16_b(),
        .led17_r(),
        .led17_g(),
        .led17_b(),
        .vga_hs(s1_hs),
        .vga_vs(s1_vs),
        .vga_r(s1_r),
        .vga_g(s1_g),
        .vga_b(s1_b)
    );

    top_board_slave #(
        .IS_P2(1'b1),
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO),
        .KA_PERIOD(SIM_KA_PERIOD),
        .BANNER_CYCLES(SIM_BANNER_CYCLES),
        .PS2_BIT_TO(SIM_PS2_TO)
    ) u_board_p2 (
        .clk(clk_s2),
        .rst_n(rst_n),
        .sw(6'b000000),
        .btn_u(1'b0),
        .btn_d(1'b0),
        .btn_l(1'b0),
        .btn_r(1'b0),
        .btn_c(1'b0),
        .ps2_clk(s2_ps2_clk),
        .ps2_data(s2_ps2_data),
        .acl_miso(1'b0),
        .acl_mosi(s2_mosi),
        .acl_sclk(s2_sclk),
        .acl_csn(s2_csn),
        .aud_pwm(s2_aud_pwm),
        .aud_sd(s2_aud_sd),
        .seg(s2_seg),
        .dp(s2_dp),
        .an(s2_an),
        .uart_tx(s2_tx),
        .uart_rx(m_p2_tx),
        .led(s2_led),
        .led16_r(),
        .led16_g(),
        .led16_b(),
        .led17_r(),
        .led17_g(),
        .led17_b(),
        .vga_hs(s2_hs),
        .vga_vs(s2_vs),
        .vga_r(s2_r),
        .vga_g(s2_g),
        .vga_b(s2_b)
    );

    // ps/2 serial key senders (11-bit frame with odd parity)
    task send_ps2_m(input logic [7:0] sc);
        logic [10:0] f;
        int i;
        f = {1'b1, ~(^sc), sc, 1'b0};
        for (i = 0; i < 11; i++) begin
            m_ps2_data = f[i];
            #(PS2_HALF_NS / 2);
            m_ps2_clk = 1'b0;
            #(PS2_HALF_NS);
            m_ps2_clk = 1'b1;
            #(PS2_HALF_NS / 2);
        end
        m_ps2_data = 1'b1;
        #(PS2_HALF_NS * 2);
    endtask

    task tap_m(input logic [7:0] sc);
        send_ps2_m(sc);
        send_ps2_m(8'hF0);
        send_ps2_m(sc);
    endtask

    task send_ps2_s1(input logic [7:0] sc);
        logic [10:0] f;
        int i;
        f = {1'b1, ~(^sc), sc, 1'b0};
        for (i = 0; i < 11; i++) begin
            s1_ps2_data = f[i];
            #(PS2_HALF_NS / 2);
            s1_ps2_clk = 1'b0;
            #(PS2_HALF_NS);
            s1_ps2_clk = 1'b1;
            #(PS2_HALF_NS / 2);
        end
        s1_ps2_data = 1'b1;
        #(PS2_HALF_NS * 2);
    endtask

    task tap_s1(input logic [7:0] sc);
        send_ps2_s1(sc);
        send_ps2_s1(8'hF0);
        send_ps2_s1(sc);
    endtask

    task send_ps2_s2(input logic [7:0] sc);
        logic [10:0] f;
        int i;
        f = {1'b1, ~(^sc), sc, 1'b0};
        for (i = 0; i < 11; i++) begin
            s2_ps2_data = f[i];
            #(PS2_HALF_NS / 2);
            s2_ps2_clk = 1'b0;
            #(PS2_HALF_NS);
            s2_ps2_clk = 1'b1;
            #(PS2_HALF_NS / 2);
        end
        s2_ps2_data = 1'b1;
        #(PS2_HALF_NS * 2);
    endtask

    task tap_s2(input logic [7:0] sc);
        send_ps2_s2(sc);
        send_ps2_s2(8'hF0);
        send_ps2_s2(sc);
    endtask

    // count vga hsync pulses on all 3 boards once mmcm has locked
    int m_hs_cnt = 0;
    int s1_hs_cnt = 0;
    int s2_hs_cnt = 0;

    always @(negedge m_hs) begin
        if (m_led[2]) begin
            m_hs_cnt++;
        end
    end

    always @(negedge s1_hs) begin
        if (s1_led[2]) begin
            s1_hs_cnt++;
        end
    end

    always @(negedge s2_hs) begin
        if (s2_led[2]) begin
            s2_hs_cnt++;
        end
    end

    int err_cnt = 0;

    initial begin
        int guard;

        rst_n = 1'b0;
        #500;
        rst_n = 1'b1;

        // 1. wait for all 3 mmcms to lock
        $display("[TOP] Waiting for 3-board MMCM lock...");
        guard = 0;
        while (!(m_led[2] && s1_led[2] && s2_led[2]) && guard < 50_000) begin
            #100;
            guard++;
        end
        if (!(m_led[2] && s1_led[2] && s2_led[2])) begin
            $error("MMCM lock failed! m=%b s1=%b s2=%b", m_led[2], s1_led[2], s2_led[2]);
            err_cnt++;
        end
        if (s1_led[1] !== 1'b0 || s2_led[1] !== 1'b1) begin
            $error("IS_P2 LED ID mismatch: s1=%b s2=%b", s1_led[1], s2_led[1]);
            err_cnt++;
        end

        // 2. wait for uart links to come up
        $display("[TOP] Waiting for automatic 3-board UART link bring-up...");
        guard = 0;
        while (!(m_led[0] && m_led[1] && s1_led[0] && s2_led[0]) && guard < 100_000) begin
            #100;
            guard++;
        end
        if (!(m_led[0] && m_led[1] && s1_led[0] && s2_led[0])) begin
            $error("Link bring-up failed! m=%b s1=%b s2=%b", m_led[1:0], s1_led[0], s2_led[0]);
            err_cnt++;
        end

        // wait for initial resync burst to finish before sending keys
        guard = 0;
        while ((!u_board_master.u_master_core.u_bridge.p1_tx_empty || u_board_master.p1_pkt_tx_busy ||
                !u_board_master.u_master_core.u_bridge.p2_tx_empty || u_board_master.p2_pkt_tx_busy) &&
               guard < 150_000) begin
            #100;
            guard++;
        end
        #200_000;

        // 3. master presses enter (0x5a) -> all 3 boards go to placement
        $display("[TOP] Sending real PS/2 Enter on Master -> PLACEMENT...");
        tap_m(8'h5A);
        guard = 0;
        while (!(m_led[5:4] == SCR_PLACEMENT && s1_led[5:4] == SCR_PLACEMENT && s2_led[5:4] == SCR_PLACEMENT) && guard < 150_000) begin
            #100;
            guard++;
        end
        if (!(m_led[5:4] == SCR_PLACEMENT && s1_led[5:4] == SCR_PLACEMENT && s2_led[5:4] == SCR_PLACEMENT)) begin
            $error("Failed entering PLACEMENT: m=%0d s1=%0d s2=%0d", m_led[5:4], s1_led[5:4], s2_led[5:4]);
            err_cnt++;
        end

        // 4. both slaves press space (0x29) to ready up -> battle starts on p1 turn
        $display("[TOP] Sending real PS/2 Space (Ready) on P1 & P2 -> BATTLE...");
        fork
            tap_s1(8'h29);
            tap_s2(8'h29);
        join
        guard = 0;
        while (!(m_led[5:4] == SCR_BATTLE && s1_led[5:4] == SCR_BATTLE && s2_led[5:4] == SCR_BATTLE) && guard < 100_000) begin
            #100;
            guard++;
        end
        if (!(m_led[5:4] == SCR_BATTLE && s1_led[5:4] == SCR_BATTLE && s2_led[5:4] == SCR_BATTLE &&
              m_led[7:6] == TURN_P1 && s1_led[7:6] == TURN_P1 && s2_led[7:6] == TURN_P1)) begin
            $error("Failed entering BATTLE: scr=(%0d,%0d,%0d) trn=(%0d,%0d,%0d)",
                m_led[5:4], s1_led[5:4], s2_led[5:4], m_led[7:6], s1_led[7:6], s2_led[7:6]);
            err_cnt++;
        end

        // 5. p1 presses space (0x29) to fire -> turn switches to p2
        $display("[TOP] Sending real PS/2 Space (Fire) on P1 -> turn switches to P2...");
        tap_s1(8'h29);
        guard = 0;
        while (!(m_led[7:6] == TURN_P2 && s1_led[7:6] == TURN_P2 && s2_led[7:6] == TURN_P2) && guard < 100_000) begin
            #100;
            guard++;
        end
        if (!(m_led[7:6] == TURN_P2 && s1_led[7:6] == TURN_P2 && s2_led[7:6] == TURN_P2)) begin
            $error("Turn did not switch to P2 after P1 fire! trn=(%0d,%0d,%0d)", m_led[7:6], s1_led[7:6], s2_led[7:6]);
            err_cnt++;
        end

        // 5b. player 3 steers tactical cursor via PS/2 D (0x23) and toggles CRT/7-seg switches
        $display("[TOP] Testing Master P3 PS/2 aim + SW2/SW3 peripherals...");
        tap_m(8'h23); // 'D' right -> aim_col 7 -> 8
        #5_000;
        if (u_board_master.aim_col !== 4'd8) begin
            $error("Master P3 tactical cursor did not move on PS/2 D: aim_col=%0d", u_board_master.aim_col);
            err_cnt++;
        end
        m_sw = 5'b01100; // enable sw[2]=CRT and sw[3]=accel 7-seg telemetry
        #2_000;
        if (^m_seg === 1'bx || ^m_an === 1'bx) begin
            $error("X/Z on Master 7-seg in telemetry mode: an=%b seg=%b", m_an, m_seg);
            err_cnt++;
        end
        m_sw = 5'b00000;

        // 6. master simultaneous BTNL+BTNR soft-reset -> returns all 3 boards to MENU without mode glitch
        $display("[TOP] Testing Master BTNL+BTNR soft-reset -> MENU...");
        m_btn_l = 1'b1;
        m_btn_r = 1'b1;
        #1_000;
        m_btn_l = 1'b0;
        m_btn_r = 1'b0;
        guard = 0;
        while (!(m_led[5:4] == SCR_MENU && s1_led[5:4] == SCR_MENU && s2_led[5:4] == SCR_MENU) && guard < 100_000) begin
            #100;
            guard++;
        end
        if (!(m_led[5:4] == SCR_MENU && s1_led[5:4] == SCR_MENU && s2_led[5:4] == SCR_MENU)) begin
            $error("BTNL+BTNR soft-reset failed! scr=(%0d,%0d,%0d)", m_led[5:4], s1_led[5:4], s2_led[5:4]);
            err_cnt++;
        end
        if (m_led[3] !== 1'b1) begin
            $error("BTNL+BTNR soft-reset glitched round_limit_en! led[3]=%b", m_led[3]);
            err_cnt++;
        end

        // 7. check vga scanout, rgb for x/z, and uart error leds
        if (m_hs_cnt < 100 || s1_hs_cnt < 100 || s2_hs_cnt < 100) begin
            $error("VGA HSYNC not running properly: m=%0d s1=%0d s2=%0d", m_hs_cnt, s1_hs_cnt, s2_hs_cnt);
            err_cnt++;
        end
        if (^m_r === 1'bx || ^m_g === 1'bx || ^m_b === 1'bx ||
            ^s1_r === 1'bx || ^s1_g === 1'bx || ^s1_b === 1'bx ||
            ^s2_r === 1'bx || ^s2_g === 1'bx || ^s2_b === 1'bx) begin
            $error("X/Z detected on top-level VGA RGB outputs!");
            err_cnt++;
        end
        if (m_led[15:8] !== 8'd0 || s1_led[15:8] !== 8'd0 || s2_led[15:8] !== 8'd0) begin
            $error("Unexpected UART link errors: m=%02h s1=%02h s2=%02h", m_led[15:8], s1_led[15:8], s2_led[15:8]);
            err_cnt++;
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_top_3board (3-board MMCM + PS/2 + UART + VGA top-level integration passed with 0 errors; HSYNC=%0d/%0d/%0d)",
                m_hs_cnt, s1_hs_cnt, s2_hs_cnt);
        end else begin
            $fatal(1, "FAIL: tb_top_3board (%0d errors)", err_cnt);
        end

        $finish;
    end

endmodule