`timescale 1ns / 1ps

// testbench: tb_interboard_link
// author:    Kuku Dompreh (5707231)
// purpose:   full 3-board (master + 2 slaves) layer-1 + layer-2 simulation;
//            checks dual-link sync, clock drift, simultaneous tx, crc retry, ack loss/dedup,
//            mid-packet inter-byte timeout, and link-lost resync recovery

module tb_interboard_link;

    // scaled down timeouts so the whole sim finishes in a few ms
    localparam int SIM_IB_TO = 25_000; // 250 us
    localparam int SIM_ACK_TO = 250_000; // 2.5 ms
    localparam int SIM_LINK_TO = 600_000; // 6.0 ms

    localparam logic [7:0] OP_RESYNC_REQ = 8'h02;
    localparam logic [7:0] OP_PLACE_UPD = 8'h10;
    localparam logic [7:0] OP_ACT_FIRE = 8'h11;
    localparam logic [7:0] OP_SYNC_STATE = 8'h20;
    localparam logic [7:0] OP_SHOT_RES = 8'h21;
    localparam logic [7:0] OP_SHIP_SYNC = 8'h22;

    // 3 separate board clocks (+1% on s1, -1% on s2 to test crystal drift)
    logic clk_m = 1'b0;
    logic clk_s1 = 1'b0;
    logic clk_s2 = 1'b0;
    logic rst_n;

    always #5.00 clk_m = ~clk_m; // 100.0 MHz
    always #4.95 clk_s1 = ~clk_s1; // 101.0 MHz
    always #5.05 clk_s2 = ~clk_s2; // 99.0 MHz

    // fault injection switches for testing retries and timeouts
    logic corrupt_s1_to_m = 1'b0;
    logic cut_s1_to_m = 1'b0;
    logic cut_m_to_s1 = 1'b0;
    logic cut_s2_to_m = 1'b0;

    // pmod uart wires between boards
    logic m_p1_tx_pin, m_p1_rx_pin;
    logic m_p2_tx_pin, m_p2_rx_pin;
    logic s1_tx_pin, s1_rx_pin;
    logic s2_tx_pin, s2_rx_pin;

    // cut holds the uart line high (idle), corrupt flips the wire level
    assign m_p1_rx_pin = cut_s1_to_m ? 1'b1 : (corrupt_s1_to_m ? ~s1_tx_pin : s1_tx_pin);
    assign s1_rx_pin = cut_m_to_s1 ? 1'b1 : m_p1_tx_pin;
    assign m_p2_rx_pin = cut_s2_to_m ? 1'b1 : s2_tx_pin;
    assign s2_rx_pin = m_p2_tx_pin;

    // master (board 3) signals
    logic m_rx_tick, m_tx_tick;

    logic m_p1_rx_sync, m_p1_u_tx_start, m_p1_u_tx_busy, m_p1_u_tx_done;
    logic [7:0] m_p1_u_tx_data, m_p1_u_rx_data;
    logic m_p1_u_rx_valid, m_p1_u_rx_ferr;
    logic m_p1_tx_req, m_p1_tx_busy, m_p1_rx_valid, m_p1_link_ok;
    logic [7:0] m_p1_tx_op, m_p1_rx_op, m_p1_err_cnt;
    logic [39:0] m_p1_tx_pay, m_p1_rx_pay;

    logic m_p2_rx_sync, m_p2_u_tx_start, m_p2_u_tx_busy, m_p2_u_tx_done;
    logic [7:0] m_p2_u_tx_data, m_p2_u_rx_data;
    logic m_p2_u_rx_valid, m_p2_u_rx_ferr;
    logic m_p2_tx_req, m_p2_tx_busy, m_p2_rx_valid, m_p2_link_ok;
    logic [7:0] m_p2_tx_op, m_p2_rx_op, m_p2_err_cnt;
    logic [39:0] m_p2_tx_pay, m_p2_rx_pay;

    // slave 1 (board 1) signals
    logic s1_rx_tick, s1_tx_tick;
    logic s1_rx_sync, s1_u_tx_start, s1_u_tx_busy, s1_u_tx_done;
    logic [7:0] s1_u_tx_data, s1_u_rx_data;
    logic s1_u_rx_valid, s1_u_rx_ferr;
    logic s1_tx_req, s1_tx_busy, s1_rx_valid, s1_link_ok;
    logic [7:0] s1_tx_op, s1_rx_op, s1_err_cnt;
    logic [39:0] s1_tx_pay, s1_rx_pay;

    // slave 2 (board 2) signals
    logic s2_rx_tick, s2_tx_tick;
    logic s2_rx_sync, s2_u_tx_start, s2_u_tx_busy, s2_u_tx_done;
    logic [7:0] s2_u_tx_data, s2_u_rx_data;
    logic s2_u_rx_valid, s2_u_rx_ferr;
    logic s2_tx_req, s2_tx_busy, s2_rx_valid, s2_link_ok;
    logic [7:0] s2_tx_op, s2_rx_op, s2_err_cnt;
    logic [39:0] s2_tx_pay, s2_rx_pay;

    // board 3: master (2 links)

    baud_gen u_m_baud (
        .clk(clk_m),
        .rst_n(rst_n),
        .rx_tick(m_rx_tick),
        .tx_tick(m_tx_tick)
    );

    // master port 1 (connects to slave 1)
    sync_2ff u_m_p1_sync (
        .clk(clk_m), .rst_n(rst_n),
        .async_in(m_p1_rx_pin), .sync_out(m_p1_rx_sync)
    );

    uart_tx u_m_p1_tx (
        .clk(clk_m), .rst_n(rst_n),
        .tx_tick(m_tx_tick), .tx_start(m_p1_u_tx_start),
        .tx_data(m_p1_u_tx_data), .tx_busy(m_p1_u_tx_busy),
        .tx_done(m_p1_u_tx_done), .uart_tx(m_p1_tx_pin)
    );

    uart_rx u_m_p1_rx (
        .clk(clk_m), .rst_n(rst_n),
        .rx_tick(m_rx_tick), .rx_sync(m_p1_rx_sync),
        .rx_data(m_p1_u_rx_data), .rx_valid(m_p1_u_rx_valid),
        .rx_frame_err(m_p1_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_m_link_p1 (
        .clk(clk_m), .rst_n(rst_n),
        .tx_start(m_p1_u_tx_start), .tx_data(m_p1_u_tx_data), .tx_busy(m_p1_u_tx_busy),
        .rx_data(m_p1_u_rx_data), .rx_valid(m_p1_u_rx_valid), .rx_frame_err(m_p1_u_rx_ferr),
        .pkt_tx_req(m_p1_tx_req), .pkt_tx_op(m_p1_tx_op), .pkt_tx_pay(m_p1_tx_pay), .pkt_tx_busy(m_p1_tx_busy),
        .pkt_rx_valid(m_p1_rx_valid), .pkt_rx_op(m_p1_rx_op), .pkt_rx_pay(m_p1_rx_pay),
        .link_ok(m_p1_link_ok), .link_err_cnt(m_p1_err_cnt), .pkt_tx_fail()
    );

    // master port 2 (connects to slave 2)
    sync_2ff u_m_p2_sync (
        .clk(clk_m), .rst_n(rst_n),
        .async_in(m_p2_rx_pin), .sync_out(m_p2_rx_sync)
    );

    uart_tx u_m_p2_tx (
        .clk(clk_m), .rst_n(rst_n),
        .tx_tick(m_tx_tick), .tx_start(m_p2_u_tx_start),
        .tx_data(m_p2_u_tx_data), .tx_busy(m_p2_u_tx_busy),
        .tx_done(m_p2_u_tx_done), .uart_tx(m_p2_tx_pin)
    );

    uart_rx u_m_p2_rx (
        .clk(clk_m), .rst_n(rst_n),
        .rx_tick(m_rx_tick), .rx_sync(m_p2_rx_sync),
        .rx_data(m_p2_u_rx_data), .rx_valid(m_p2_u_rx_valid),
        .rx_frame_err(m_p2_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_m_link_p2 (
        .clk(clk_m), .rst_n(rst_n),
        .tx_start(m_p2_u_tx_start), .tx_data(m_p2_u_tx_data), .tx_busy(m_p2_u_tx_busy),
        .rx_data(m_p2_u_rx_data), .rx_valid(m_p2_u_rx_valid), .rx_frame_err(m_p2_u_rx_ferr),
        .pkt_tx_req(m_p2_tx_req), .pkt_tx_op(m_p2_tx_op), .pkt_tx_pay(m_p2_tx_pay), .pkt_tx_busy(m_p2_tx_busy),
        .pkt_rx_valid(m_p2_rx_valid), .pkt_rx_op(m_p2_rx_op), .pkt_rx_pay(m_p2_rx_pay),
        .link_ok(m_p2_link_ok), .link_err_cnt(m_p2_err_cnt), .pkt_tx_fail()
    );

    // board 1: slave 1

    baud_gen u_s1_baud (
        .clk(clk_s1), .rst_n(rst_n),
        .rx_tick(s1_rx_tick), .tx_tick(s1_tx_tick)
    );

    sync_2ff u_s1_sync (
        .clk(clk_s1), .rst_n(rst_n),
        .async_in(s1_rx_pin), .sync_out(s1_rx_sync)
    );

    uart_tx u_s1_tx (
        .clk(clk_s1), .rst_n(rst_n),
        .tx_tick(s1_tx_tick), .tx_start(s1_u_tx_start),
        .tx_data(s1_u_tx_data), .tx_busy(s1_u_tx_busy),
        .tx_done(s1_u_tx_done), .uart_tx(s1_tx_pin)
    );

    uart_rx u_s1_rx (
        .clk(clk_s1), .rst_n(rst_n),
        .rx_tick(s1_rx_tick), .rx_sync(s1_rx_sync),
        .rx_data(s1_u_rx_data), .rx_valid(s1_u_rx_valid),
        .rx_frame_err(s1_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_s1_link (
        .clk(clk_s1), .rst_n(rst_n),
        .tx_start(s1_u_tx_start), .tx_data(s1_u_tx_data), .tx_busy(s1_u_tx_busy),
        .rx_data(s1_u_rx_data), .rx_valid(s1_u_rx_valid), .rx_frame_err(s1_u_rx_ferr),
        .pkt_tx_req(s1_tx_req), .pkt_tx_op(s1_tx_op), .pkt_tx_pay(s1_tx_pay), .pkt_tx_busy(s1_tx_busy),
        .pkt_rx_valid(s1_rx_valid), .pkt_rx_op(s1_rx_op), .pkt_rx_pay(s1_rx_pay),
        .link_ok(s1_link_ok), .link_err_cnt(s1_err_cnt), .pkt_tx_fail()
    );

    // board 2: slave 2

    baud_gen u_s2_baud (
        .clk(clk_s2), .rst_n(rst_n),
        .rx_tick(s2_rx_tick), .tx_tick(s2_tx_tick)
    );

    sync_2ff u_s2_sync (
        .clk(clk_s2), .rst_n(rst_n),
        .async_in(s2_rx_pin), .sync_out(s2_rx_sync)
    );

    uart_tx u_s2_tx (
        .clk(clk_s2), .rst_n(rst_n),
        .tx_tick(s2_tx_tick), .tx_start(s2_u_tx_start),
        .tx_data(s2_u_tx_data), .tx_busy(s2_u_tx_busy),
        .tx_done(s2_u_tx_done), .uart_tx(s2_tx_pin)
    );

    uart_rx u_s2_rx (
        .clk(clk_s2), .rst_n(rst_n),
        .rx_tick(s2_rx_tick), .rx_sync(s2_rx_sync),
        .rx_data(s2_u_rx_data), .rx_valid(s2_u_rx_valid),
        .rx_frame_err(s2_u_rx_ferr)
    );

    link_ctrl #(
        .INTERBYTE_TO(SIM_IB_TO),
        .ACK_TO(SIM_ACK_TO),
        .LINK_TO(SIM_LINK_TO)
    ) u_s2_link (
        .clk(clk_s2), .rst_n(rst_n),
        .tx_start(s2_u_tx_start), .tx_data(s2_u_tx_data), .tx_busy(s2_u_tx_busy),
        .rx_data(s2_u_rx_data), .rx_valid(s2_u_rx_valid), .rx_frame_err(s2_u_rx_ferr),
        .pkt_tx_req(s2_tx_req), .pkt_tx_op(s2_tx_op), .pkt_tx_pay(s2_tx_pay), .pkt_tx_busy(s2_tx_busy),
        .pkt_rx_valid(s2_rx_valid), .pkt_rx_op(s2_rx_op), .pkt_rx_pay(s2_rx_pay),
        .link_ok(s2_link_ok), .link_err_cnt(s2_err_cnt), .pkt_tx_fail()
    );

    // rx monitors (count packets and remember last opcode/payload on each port)
    int err_cnt = 0;
    int m_p1_rx_cnt = 0;
    int m_p2_rx_cnt = 0;
    int s1_rx_cnt = 0;
    int s2_rx_cnt = 0;
    logic [7:0] m_p1_last_op, m_p2_last_op, s1_last_op, s2_last_op;
    logic [39:0] m_p1_last_pay, m_p2_last_pay, s1_last_pay, s2_last_pay;

    always @(posedge clk_m) begin
        if (m_p1_rx_valid) begin
            m_p1_rx_cnt = m_p1_rx_cnt + 1;
            m_p1_last_op <= m_p1_rx_op;
            m_p1_last_pay <= m_p1_rx_pay;
        end
        if (m_p2_rx_valid) begin
            m_p2_rx_cnt = m_p2_rx_cnt + 1;
            m_p2_last_op <= m_p2_rx_op;
            m_p2_last_pay <= m_p2_rx_pay;
        end
    end

    always @(posedge clk_s1) begin
        if (s1_rx_valid) begin
            s1_rx_cnt = s1_rx_cnt + 1;
            s1_last_op <= s1_rx_op;
            s1_last_pay <= s1_rx_pay;
        end
    end

    always @(posedge clk_s2) begin
        if (s2_rx_valid) begin
            s2_rx_cnt = s2_rx_cnt + 1;
            s2_last_op <= s2_rx_op;
            s2_last_pay <= s2_rx_pay;
        end
    end

    // helper tasks to pulse pkt_tx_req on each board

    task send_s1(input logic [7:0] op, input logic [39:0] pay);
        @(posedge clk_s1);
        s1_tx_op <= op;
        s1_tx_pay <= pay;
        s1_tx_req <= 1'b1;
        @(posedge clk_s1);
        s1_tx_req <= 1'b0;
        @(posedge clk_s1);
    endtask

    task send_s2(input logic [7:0] op, input logic [39:0] pay);
        @(posedge clk_s2);
        s2_tx_op <= op;
        s2_tx_pay <= pay;
        s2_tx_req <= 1'b1;
        @(posedge clk_s2);
        s2_tx_req <= 1'b0;
        @(posedge clk_s2);
    endtask

    task send_m_p1(input logic [7:0] op, input logic [39:0] pay);
        @(posedge clk_m);
        m_p1_tx_op <= op;
        m_p1_tx_pay <= pay;
        m_p1_tx_req <= 1'b1;
        @(posedge clk_m);
        m_p1_tx_req <= 1'b0;
        @(posedge clk_m);
    endtask

    task send_m_p2(input logic [7:0] op, input logic [39:0] pay);
        @(posedge clk_m);
        m_p2_tx_op <= op;
        m_p2_tx_pay <= pay;
        m_p2_tx_req <= 1'b1;
        @(posedge clk_m);
        m_p2_tx_req <= 1'b0;
        @(posedge clk_m);
    endtask

    // wait tasks with ~12 ms cycle timeout so sim never hangs forever

    task wait_s1_done(input string tag);
        int cnt;
        cnt = 0;
        while (s1_tx_busy && cnt < 1_200_000) begin
            @(posedge clk_s1);
            cnt = cnt + 1;
        end
        if (s1_tx_busy) begin
            $error("timeout waiting for %s", tag);
            err_cnt = err_cnt + 1;
        end
    endtask

    task wait_s2_done(input string tag);
        int cnt;
        cnt = 0;
        while (s2_tx_busy && cnt < 1_200_000) begin
            @(posedge clk_s2);
            cnt = cnt + 1;
        end
        if (s2_tx_busy) begin
            $error("timeout waiting for %s", tag);
            err_cnt = err_cnt + 1;
        end
    endtask

    task wait_m_p1_done(input string tag);
        int cnt;
        cnt = 0;
        while (m_p1_tx_busy && cnt < 1_200_000) begin
            @(posedge clk_m);
            cnt = cnt + 1;
        end
        if (m_p1_tx_busy) begin
            $error("timeout waiting for %s", tag);
            err_cnt = err_cnt + 1;
        end
    endtask

    task wait_m_p2_done(input string tag);
        int cnt;
        cnt = 0;
        while (m_p2_tx_busy && cnt < 1_200_000) begin
            @(posedge clk_m);
            cnt = cnt + 1;
        end
        if (m_p2_tx_busy) begin
            $error("timeout waiting for %s", tag);
            err_cnt = err_cnt + 1;
        end
    endtask

    // main test sequence

    initial begin
        int prev_cnt;
        int rx_seen;
        logic [7:0] prev_err;

        rst_n = 1'b0;
        m_p1_tx_req = 1'b0;
        m_p1_tx_op = 8'd0;
        m_p1_tx_pay = 40'd0;
        m_p2_tx_req = 1'b0;
        m_p2_tx_op = 8'd0;
        m_p2_tx_pay = 40'd0;
        s1_tx_req = 1'b0;
        s1_tx_op = 8'd0;
        s1_tx_pay = 40'd0;
        s2_tx_req = 1'b0;
        s2_tx_op = 8'd0;
        s2_tx_pay = 40'd0;

        repeat (20) @(posedge clk_m);
        rst_n = 1'b1;
        repeat (20) @(posedge clk_m);

        // test 1: both slaves send PLACE_UPD to master, then master broadcasts SYNC_STATE

        fork
            send_s1(OP_PLACE_UPD, 40'h00_00_00_12_A5); // has 0xA5 inside payload to check parser doesn't resync mid-frame
            send_s2(OP_PLACE_UPD, 40'h00_00_00_54_90);
        join
        wait_s1_done("s1_tx_busy (t1)");
        wait_s2_done("s2_tx_busy (t1)");

        if (m_p1_rx_cnt != 1 || m_p1_last_op !== OP_PLACE_UPD || m_p1_last_pay !== 40'h00_00_00_12_A5) begin
            $error("t1 master p1 rx bad: cnt=%0d op=0x%02h pay=0x%010h", m_p1_rx_cnt, m_p1_last_op, m_p1_last_pay);
            err_cnt = err_cnt + 1;
        end
        if (m_p2_rx_cnt != 1 || m_p2_last_op !== OP_PLACE_UPD || m_p2_last_pay !== 40'h00_00_00_54_90) begin
            $error("t1 master p2 rx bad: cnt=%0d op=0x%02h pay=0x%010h", m_p2_rx_cnt, m_p2_last_op, m_p2_last_pay);
            err_cnt = err_cnt + 1;
        end

        // broadcast SYNC_STATE (fire-and-forget, no ack)
        fork
            send_m_p1(OP_SYNC_STATE, 40'h74_63_77_F0_A1);
            send_m_p2(OP_SYNC_STATE, 40'h74_63_77_F0_A1);
        join
        wait_m_p1_done("m_p1_tx_busy (t1)");
        wait_m_p2_done("m_p2_tx_busy (t1)");
        #100_000; // give slaves a moment to finish receiving last byte

        if (s1_rx_cnt != 1 || s2_rx_cnt != 1 || !m_p1_link_ok || !s1_link_ok || !m_p2_link_ok || !s2_link_ok) begin
            $error("t1 sync_state / link_ok failed");
            err_cnt = err_cnt + 1;
        end

        // test 2: simultaneous head-on reliable tx (checks ack priority prevents deadlock)

        fork
            send_s1(OP_ACT_FIRE, 40'h00_00_00_00_53);
            send_m_p1(OP_SHIP_SYNC, 40'h00_00_00_21_9E);
        join
        wait_s1_done("s1_tx_busy (t2)");
        wait_m_p1_done("m_p1_tx_busy (t2)");

        if (m_p1_rx_cnt != 2 || m_p1_last_op !== OP_ACT_FIRE || s1_rx_cnt != 2 || s1_last_op !== OP_SHIP_SYNC) begin
            $error("t2 head-on exchange failed: m_cnt=%0d s1_cnt=%0d", m_p1_rx_cnt, s1_rx_cnt);
            err_cnt = err_cnt + 1;
        end

        // test 3: bit flip inside payload -> crc-8 drops packet, slave 1 retries

        prev_cnt = m_p1_rx_cnt;
        prev_err = m_p1_err_cnt;

        fork
            send_s1(OP_PLACE_UPD, 40'h00_00_00_34_68);
            begin
                // wait for first 4 bytes (sync, op, seq, pay0) then corrupt 1 bit in pay1
                rx_seen = 0;
                while (rx_seen < 4) begin
                    @(posedge clk_m);
                    if (m_p1_u_rx_valid) begin
                        rx_seen = rx_seen + 1;
                    end
                end
                #35_000;
                corrupt_s1_to_m = 1'b1;
                #8_640; // ~1 bit period at 115200 baud
                corrupt_s1_to_m = 1'b0;
            end
        join
        wait_s1_done("s1_tx_busy (t3)");

        if (m_p1_err_cnt <= prev_err || m_p1_rx_cnt != prev_cnt + 1 || m_p1_last_op !== OP_PLACE_UPD || m_p1_last_pay !== 40'h00_00_00_34_68) begin
            $error("t3 crc retry failed: err_cnt=%0d rx_cnt=%0d op=0x%02h", m_p1_err_cnt, m_p1_rx_cnt, m_p1_last_op);
            err_cnt = err_cnt + 1;
        end

        // test 4: dropped ack -> slave 1 retries same seq, master deduplicates it

        prev_cnt = m_p1_rx_cnt;

        fork
            send_s1(OP_ACT_FIRE, 40'h00_00_00_00_6A);
            begin
                // wait until master receives the packet, then cut return line so ack is lost
                @(posedge clk_m);
                while (!m_p1_rx_valid) begin
                    @(posedge clk_m);
                end
                cut_m_to_s1 = 1'b1;
                #1_200_000;
                cut_m_to_s1 = 1'b0;
            end
        join
        wait_s1_done("s1_tx_busy (t4)");

        if (m_p1_rx_cnt != prev_cnt + 1) begin
            $error("t4 dedup failed: expected rx_cnt=%0d, got %0d", prev_cnt + 1, m_p1_rx_cnt);
            err_cnt = err_cnt + 1;
        end

        // test 5: mid-packet drop on link 2 -> inter-byte timeout resets parser, retry succeeds

        prev_cnt = m_p2_rx_cnt;
        prev_err = m_p2_err_cnt;

        fork
            send_s2(OP_ACT_FIRE, 40'h00_00_00_00_1F);
            begin
                // let 3 bytes through then cut the wire
                rx_seen = 0;
                while (rx_seen < 3) begin
                    @(posedge clk_m);
                    if (m_p2_u_rx_valid) begin
                        rx_seen = rx_seen + 1;
                    end
                end
                cut_s2_to_m = 1'b1;
                #1_200_000; // longer than inter-byte timeout, shorter than ack retry timeout
                cut_s2_to_m = 1'b0;
            end
        join
        wait_s2_done("s2_tx_busy (t5)");

        if (m_p2_err_cnt <= prev_err || m_p2_rx_cnt != prev_cnt + 1 || m_p2_last_pay !== 40'h00_00_00_00_1F) begin
            $error("t5 mid-packet timeout recovery failed: err=%0d rx_cnt=%0d", m_p2_err_cnt, m_p2_rx_cnt);
            err_cnt = err_cnt + 1;
        end

        // test 6: link-lost watchdog -> reconnect cable and resync

        cut_s1_to_m = 1'b1;
        cut_m_to_s1 = 1'b1;
        #7_000_000; // longer than 6 ms SIM_LINK_TO

        if (m_p1_link_ok !== 1'b0 || s1_link_ok !== 1'b0) begin
            $error("t6 link_ok did not drop: m=%b s1=%b", m_p1_link_ok, s1_link_ok);
            err_cnt = err_cnt + 1;
        end

        // plug cable back in and run resync
        cut_s1_to_m = 1'b0;
        cut_m_to_s1 = 1'b0;
        #50_000;

        send_s1(OP_RESYNC_REQ, 40'd0);
        wait_s1_done("s1_tx_busy (t6 resync)");

        send_m_p1(OP_SYNC_STATE, 40'h74_63_77_E0_A1);
        wait_m_p1_done("m_p1_tx_busy (t6 sync)");
        send_m_p1(OP_SHOT_RES, 40'h00_00_00_25_63);
        wait_m_p1_done("m_p1_tx_busy (t6 shot)");

        if (!m_p1_link_ok || !s1_link_ok || s1_last_op !== OP_SHOT_RES) begin
            $error("t6 resync recovery failed: m_ok=%b s1_ok=%b last_op=0x%02h", m_p1_link_ok, s1_link_ok, s1_last_op);
            err_cnt = err_cnt + 1;
        end

        // test 7: fire-and-forget SYNC_STATE heartbeats must NOT increment tx_seq_next
        // (regression check for 256-packet sequence wraparound silent-drop bug)
        begin
            logic [7:0] seq_before;
            int hb_i;
            int s1_before;

            seq_before = u_m_link_p1.tx_seq_next;
            s1_before = s1_rx_cnt;
            for (hb_i = 0; hb_i < 8; hb_i = hb_i + 1) begin
                send_m_p1(OP_SYNC_STATE, 40'h74_63_77_E0_A1 + hb_i);
                wait_m_p1_done("m_p1_tx_busy (t7 hb)");
            end
            #100_000;
            if (u_m_link_p1.tx_seq_next !== seq_before) begin
                $error("t7 SYNC_STATE advanced tx_seq_next: before=%0d after=%0d", seq_before, u_m_link_p1.tx_seq_next);
                err_cnt = err_cnt + 1;
            end
            if (s1_rx_cnt != s1_before + 8) begin
                $error("t7 SYNC_STATE heartbeats dropped: got %0d, exp 8", s1_rx_cnt - s1_before);
                err_cnt = err_cnt + 1;
            end

            // subsequent reliable packet must increment seq by exactly 1 and be accepted cleanly
            prev_cnt = s1_rx_cnt;
            send_m_p1(OP_SHIP_SYNC, 40'h00_00_00_11_22);
            wait_m_p1_done("m_p1_tx_busy (t7 rel)");
            if (s1_rx_cnt != prev_cnt + 1 || s1_last_op !== OP_SHIP_SYNC ||
                s1_last_pay !== 40'h00_00_00_11_22 || u_m_link_p1.tx_seq_next !== (seq_before + 8'd1)) begin
                $error("t7 reliable packet after heartbeats failed: cnt=%0d op=0x%02h seq=%0d",
                       s1_rx_cnt - prev_cnt, s1_last_op, u_m_link_p1.tx_seq_next);
                err_cnt = err_cnt + 1;
            end
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_interboard_link (all 7 multi-board tests passed)");
        end
        else begin
            $fatal(1, "FAIL: tb_interboard_link (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule