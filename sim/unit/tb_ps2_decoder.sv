`timescale 1ns / 1ps

// testbench: tb_ps2_decoder
// author:    Huiheng (5697826)
// purpose:   verifies ps2_rx and ps2_key_decoder across normal/extended keys,
//            held-key repeat suppression, clock glitches, framing errors, and timeout recovery

module tb_ps2_decoder;

    logic clk = 1'b0;
    logic rst_n;
    logic ps2_clk;
    logic ps2_data;

    wire [7:0] rx_data;
    wire rx_valid;
    wire rx_err;

    wire key_up, key_dn, key_lt, key_rt, key_rot;
    wire key_sel1, key_sel2, key_sel3, key_tab, key_ok, key_mode, key_esc;
    wire any_key_pulse;
    wire [7:0] last_scancode;

    always #5 clk = ~clk; // 100 MHz

    // shorter timeout (10 us) to keep simulation fast; 1 us half-period is still well above the 80 ns filter
    localparam int SIM_BIT_TO = 1_000;
    localparam int PS2_HALF_NS = 1_000;

    ps2_rx #(.BIT_TIMEOUT(SIM_BIT_TO)) u_rx (
        .clk(clk),
        .rst_n(rst_n),
        .ps2_clk(ps2_clk),
        .ps2_data(ps2_data),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_err(rx_err)
    );

    ps2_key_decoder u_dec (
        .clk(clk),
        .rst_n(rst_n),
        .scancode(rx_data),
        .sc_valid(rx_valid),
        .sc_err(rx_err),
        .key_up(key_up),
        .key_dn(key_dn),
        .key_lt(key_lt),
        .key_rt(key_rt),
        .key_rot(key_rot),
        .key_sel1(key_sel1),
        .key_sel2(key_sel2),
        .key_sel3(key_sel3),
        .key_tab(key_tab),
        .key_ok(key_ok),
        .key_mode(key_mode),
        .key_esc(key_esc),
        .any_key_pulse(any_key_pulse),
        .last_scancode(last_scancode)
    );

    // pulse counters and single-cycle width check
    int err_cnt = 0;
    int rx_err_cnt = 0;
    int cnt_up = 0, cnt_dn = 0, cnt_lt = 0, cnt_rt = 0, cnt_rot = 0;
    int cnt_s1 = 0, cnt_s2 = 0, cnt_s3 = 0, cnt_tab = 0, cnt_ok = 0, cnt_mode = 0, cnt_esc = 0;
    logic prev_any = 1'b0;

    always @(posedge clk) begin
        if (rst_n) begin
            if (rx_err) rx_err_cnt++;
            if (key_up) cnt_up++;
            if (key_dn) cnt_dn++;
            if (key_lt) cnt_lt++;
            if (key_rt) cnt_rt++;
            if (key_rot) cnt_rot++;
            if (key_sel1) cnt_s1++;
            if (key_sel2) cnt_s2++;
            if (key_sel3) cnt_s3++;
            if (key_tab) cnt_tab++;
            if (key_ok) cnt_ok++;
            if (key_mode) cnt_mode++;
            if (key_esc) cnt_esc++;

            if (any_key_pulse && prev_any) begin
                $error("Key pulse lasted > 1 clock cycle");
                err_cnt++;
            end
            prev_any <= any_key_pulse;
        end
    end

    // drive one 11-bit PS/2 frame (start, 8 data bits LSB-first, odd parity, stop)
    task send_ps2_byte(
        input logic [7:0] data,
        input bit bad_parity = 1'b0,
        input bit bad_stop = 1'b0
    );
        logic [10:0] frame;
        logic par;
        int i;
        par = ~(^data); // odd parity
        if (bad_parity) par = ~par;
        frame = {(bad_stop ? 1'b0 : 1'b1), par, data, 1'b0};

        for (i = 0; i < 11; i++) begin
            ps2_data = frame[i];
            #(PS2_HALF_NS / 2);
            ps2_clk = 1'b0; // data is sampled on the falling edge
            #(PS2_HALF_NS);
            ps2_clk = 1'b1;
            #(PS2_HALF_NS / 2);
        end
        ps2_data = 1'b1;
        #(PS2_HALF_NS * 2);
    endtask

    task send_key_tap(input logic [7:0] sc, input bit is_ext = 1'b0);
        if (is_ext) send_ps2_byte(8'hE0);
        send_ps2_byte(sc);
        if (is_ext) send_ps2_byte(8'hE0);
        send_ps2_byte(8'hF0);
        send_ps2_byte(sc);
    endtask

    initial begin
        int prev_err;

        rst_n = 1'b0;
        ps2_clk = 1'b1;
        ps2_data = 1'b1;
        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (20) @(posedge clk);

        // T1: normal mapped keys (make + break should give 1 pulse each)
        send_key_tap(8'h1D); // W -> up
        send_key_tap(8'h1B); // S -> dn
        send_key_tap(8'h1C); // A -> lt
        send_key_tap(8'h23); // D -> rt
        send_key_tap(8'h2D); // R -> rot
        send_key_tap(8'h16); // 1 -> sel1
        send_key_tap(8'h1E); // 2 -> sel2
        send_key_tap(8'h26); // 3 -> sel3
        send_key_tap(8'h0D); // Tab -> tab
        send_key_tap(8'h29); // Space -> ok
        send_key_tap(8'h5A); // Enter -> ok
        send_key_tap(8'h5A, 1'b1); // numpad Enter (E0 5A) -> ok
        send_key_tap(8'h3A); // M -> mode
        send_key_tap(8'h76); // Esc -> esc

        if (cnt_up != 1 || cnt_dn != 1 || cnt_lt != 1 || cnt_rt != 1 ||
            cnt_rot != 1 || cnt_s1 != 1 || cnt_s2 != 1 || cnt_s3 != 1 ||
            cnt_tab != 1 || cnt_ok != 3 || cnt_mode != 1 || cnt_esc != 1) begin
            $error("T1 normal keys mismatch: up=%0d dn=%0d lt=%0d rt=%0d rot=%0d s1=%0d s2=%0d s3=%0d tab=%0d ok=%0d mode=%0d esc=%0d",
                   cnt_up, cnt_dn, cnt_lt, cnt_rt, cnt_rot, cnt_s1, cnt_s2, cnt_s3, cnt_tab, cnt_ok, cnt_mode, cnt_esc);
            err_cnt++;
        end

        // T2: extended arrow keys (0xE0) vs plain numpad codes
        // non-extended 75/72/6B/74 should not trigger arrows
        send_key_tap(8'h75, 1'b0);
        send_key_tap(8'h72, 1'b0);
        send_key_tap(8'h6B, 1'b0);
        send_key_tap(8'h74, 1'b0);
        if (cnt_up != 1 || cnt_dn != 1 || cnt_lt != 1 || cnt_rt != 1) begin
            $error("T2 non-extended numpad codes triggered arrows");
            err_cnt++;
        end

        // extended arrows should each fire once
        send_key_tap(8'h75, 1'b1); // up
        send_key_tap(8'h72, 1'b1); // down
        send_key_tap(8'h6B, 1'b1); // left
        send_key_tap(8'h74, 1'b1); // right
        if (cnt_up != 2 || cnt_dn != 2 || cnt_lt != 2 || cnt_rt != 2) begin
            $error("T2 extended arrow keys failed: up=%0d dn=%0d lt=%0d rt=%0d", cnt_up, cnt_dn, cnt_lt, cnt_rt);
            err_cnt++;
        end

        // T3: typematic repeat suppression for held normal and extended keys
        // holding W (5 make codes in a row) should only pulse once until break
        repeat (5) send_ps2_byte(8'h1D);
        if (cnt_up != 3) begin
            $error("T3 normal repeat not suppressed: cnt_up=%0d (exp 3)", cnt_up);
            err_cnt++;
        end

        // tapping R while W is held should still register
        send_key_tap(8'h2D);
        if (cnt_rot != 2) begin
            $error("T3 multi-key press failed: cnt_rot=%0d", cnt_rot);
            err_cnt++;
        end

        // release W, then tap W again -> should fire once more
        send_ps2_byte(8'hF0);
        send_ps2_byte(8'h1D);
        send_key_tap(8'h1D);
        if (cnt_up != 4) begin
            $error("T3 post-release press failed: cnt_up=%0d (exp 4)", cnt_up);
            err_cnt++;
        end

        // holding extended right arrow (4 repeats) should only pulse once
        repeat (4) begin
            send_ps2_byte(8'hE0);
            send_ps2_byte(8'h74);
        end
        if (cnt_rt != 3) begin
            $error("T3 extended repeat not suppressed: cnt_rt=%0d (exp 3)", cnt_rt);
            err_cnt++;
        end

        send_ps2_byte(8'hE0);
        send_ps2_byte(8'hF0);
        send_ps2_byte(8'h74);
        send_key_tap(8'h74, 1'b1);
        if (cnt_rt != 4) begin
            $error("T3 extended post-release press failed: cnt_rt=%0d (exp 4)", cnt_rt);
            err_cnt++;
        end

        // T4: clock glitches, bad parity, bad stop bit, and truncated frame timeout
        // 30 ns spikes on ps2_clk should be rejected by the input filter
        prev_err = rx_err_cnt;
        repeat (3) begin
            ps2_clk = 1'b0;
            #30;
            ps2_clk = 1'b1;
            #200;
        end
        if (rx_err_cnt != prev_err) begin
            $error("T4 short ps2_clk glitch was not filtered");
            err_cnt++;
        end

        // bad parity on '1' -> rx_err pulses and key_sel1 stays low
        prev_err = rx_err_cnt;
        send_ps2_byte(8'h16, 1'b1, 1'b0);
        if (rx_err_cnt != prev_err + 1 || cnt_s1 != 1) begin
            $error("T4 bad parity not rejected: err=%0d s1=%0d", rx_err_cnt - prev_err, cnt_s1);
            err_cnt++;
        end

        // parity error right after 0xE0 should clear ext_flag so the next '2' decodes normally
        send_ps2_byte(8'hE0);
        send_ps2_byte(8'h75, 1'b1, 1'b0); // corrupted extended byte
        send_key_tap(8'h1E); // valid '2'
        if (cnt_s2 != 2) begin
            $error("T4 ext_flag not cleared after parity error: cnt_s2=%0d", cnt_s2);
            err_cnt++;
        end

        // bad stop bit on '3' -> rejected
        prev_err = rx_err_cnt;
        send_ps2_byte(8'h26, 1'b0, 1'b1);
        if (rx_err_cnt != prev_err + 1 || cnt_s3 != 1) begin
            $error("T4 bad stop bit not rejected");
            err_cnt++;
        end

        // send only 4 bits then stall -> timeout should reset rx and let the next Esc decode cleanly
        prev_err = rx_err_cnt;
        repeat (4) begin
            ps2_data = 1'b0;
            #(PS2_HALF_NS / 2);
            ps2_clk = 1'b0;
            #(PS2_HALF_NS);
            ps2_clk = 1'b1;
            #(PS2_HALF_NS / 2);
        end
        ps2_data = 1'b1;
        #15_000; // longer than 10 us SIM_BIT_TO
        if (rx_err_cnt != prev_err + 1) begin
            $error("T4 truncated frame timeout did not fire");
            err_cnt++;
        end

        send_key_tap(8'h76); // Esc should recover cleanly
        if (cnt_esc != 2) begin
            $error("T4 decoder did not recover after truncated frame: cnt_esc=%0d", cnt_esc);
            err_cnt++;
        end

        // T5: corrupted break prefix (0xF0 with bad parity) must not leave W stuck in key_held
        send_ps2_byte(8'h1D); // make W -> cnt_up = 5
        send_ps2_byte(8'hF0, 1'b1, 1'b0); // bad parity on break prefix -> sc_err clears key_held
        send_key_tap(8'h1D); // next tap of W must register immediately -> cnt_up = 6
        if (cnt_up != 6) begin
            $error("T5 stuck key after corrupted break prefix: cnt_up=%0d (exp 6)", cnt_up);
            err_cnt++;
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_ps2_decoder (0 errors)");
        end else begin
            $fatal(1, "FAIL: tb_ps2_decoder (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule