`timescale 1ns / 1ps

// testbench: tb_lfsr_prng
// author:    Antoine (5588504)
// purpose:   checks zero-seed recovery, mix_en lockup guard, hold behaviour,
//            output bounds, and distribution/uniformity across 4096 cycles

module tb_lfsr_prng;

    logic clk = 1'b0;
    logic rst_n;
    logic enable;
    logic mix_en;
    logic [7:0] mix_data;

    logic [15:0] rand_val;
    logic [2:0] rand_card;
    logic rand_coin;
    logic [1:0] rand_dir_p1, rand_dir_p2;
    logic [1:0] rand_ship_p1, rand_ship_p2;
    logic [3:0] rand_sonar_p1_col, rand_sonar_p2_col;
    logic [2:0] rand_sonar_p1_row, rand_sonar_p2_row;

    always #5 clk = ~clk;

    // pass zero seed on purpose to check the auto-guard works
    lfsr_prng #(.INIT_SEED(32'd0)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .mix_en(mix_en),
        .mix_data(mix_data),
        .rand_val(rand_val),
        .rand_card(rand_card),
        .rand_coin(rand_coin),
        .rand_dir_p1(rand_dir_p1),
        .rand_dir_p2(rand_dir_p2),
        .rand_ship_p1(rand_ship_p1),
        .rand_ship_p2(rand_ship_p2),
        .rand_sonar_p1_col(rand_sonar_p1_col),
        .rand_sonar_p1_row(rand_sonar_p1_row),
        .rand_sonar_p2_col(rand_sonar_p2_col),
        .rand_sonar_p2_row(rand_sonar_p2_row)
    );

    int err_cnt = 0;
    int card_hist [1:4];
    int coin_hist [0:1];
    int dir_p1_hist [0:3];
    int dir_p2_hist [0:3];
    int ship_p1_hist [0:2];
    int ship_p2_hist [0:2];
    int s_p1_col_hist [7:12];
    int s_p1_row_hist [0:6];
    int s_p2_col_hist [0:5];
    int s_p2_row_hist [0:6];

    initial begin
        int i;
        logic [15:0] held_val;
        int same_ship_cnt;

        same_ship_cnt = 0;

        // clear histogram bins
        for (i = 1; i <= 4; i++) begin
            card_hist[i] = 0;
        end
        for (i = 0; i <= 1; i++) begin
            coin_hist[i] = 0;
        end
        for (i = 0; i <= 3; i++) begin
            dir_p1_hist[i] = 0;
            dir_p2_hist[i] = 0;
        end
        for (i = 0; i <= 2; i++) begin
            ship_p1_hist[i] = 0;
            ship_p2_hist[i] = 0;
        end
        for (i = 7; i <= 12; i++) begin
            s_p1_col_hist[i] = 0;
        end
        for (i = 0; i <= 5; i++) begin
            s_p2_col_hist[i] = 0;
        end
        for (i = 0; i <= 6; i++) begin
            s_p1_row_hist[i] = 0;
            s_p2_row_hist[i] = 0;
        end

        rst_n = 1'b0;
        enable = 1'b0;
        mix_en = 1'b0;
        mix_data = 8'd0;

        repeat (5) @(posedge clk);
        if (rand_val == 16'd0) begin
            $error("zero INIT_SEED was not guarded");
            err_cnt++;
        end

        rst_n = 1'b1;
        @(posedge clk);

        // hold check when both enable and mix_en are low
        held_val = rand_val;
        repeat (5) @(posedge clk);
        if (rand_val !== held_val) begin
            $error("PRNG changed while enable=0");
            err_cnt++;
        end

        // entropy mix check
        mix_en = 1'b1;
        mix_data = 8'h5A;
        @(posedge clk);
        mix_en = 1'b0;
        @(posedge clk);
        if (rand_val === held_val) begin
            $error("mix_en did not perturb PRNG state");
            err_cnt++;
        end

        // run 4096 cycles to check bounds and rough distribution
        enable = 1'b1;
        for (i = 0; i < 4096; i++) begin
            @(posedge clk);
            if (i % 97 == 0) begin
                mix_en <= 1'b1;
                mix_data <= i[7:0];
            end else begin
                mix_en <= 1'b0;
            end

            if (rand_card < 3'd1 || rand_card > 3'd4) begin
                $error("rand_card out of range: %0d", rand_card);
                err_cnt++;
            end else begin
                card_hist[rand_card]++;
            end

            coin_hist[rand_coin]++;
            dir_p1_hist[rand_dir_p1]++;
            dir_p2_hist[rand_dir_p2]++;

            if (rand_ship_p1 > 2'd2) begin
                $error("rand_ship_p1 out of range: %0d", rand_ship_p1);
                err_cnt++;
            end else begin
                ship_p1_hist[rand_ship_p1]++;
            end

            if (rand_ship_p2 > 2'd2) begin
                $error("rand_ship_p2 out of range: %0d", rand_ship_p2);
                err_cnt++;
            end else begin
                ship_p2_hist[rand_ship_p2]++;
            end

            if (rand_ship_p1 == rand_ship_p2) begin
                same_ship_cnt++;
            end

            if (rand_sonar_p1_col < 4'd7 || rand_sonar_p1_col > 4'd12) begin
                $error("rand_sonar_p1_col out of range: %0d", rand_sonar_p1_col);
                err_cnt++;
            end else begin
                s_p1_col_hist[rand_sonar_p1_col]++;
            end

            if (rand_sonar_p1_row > 3'd6) begin
                $error("rand_sonar_p1_row out of range: %0d", rand_sonar_p1_row);
                err_cnt++;
            end else begin
                s_p1_row_hist[rand_sonar_p1_row]++;
            end

            if (rand_sonar_p2_col > 4'd5) begin
                $error("rand_sonar_p2_col out of range: %0d", rand_sonar_p2_col);
                err_cnt++;
            end else begin
                s_p2_col_hist[rand_sonar_p2_col]++;
            end

            if (rand_sonar_p2_row > 3'd6) begin
                $error("rand_sonar_p2_row out of range: %0d", rand_sonar_p2_row);
                err_cnt++;
            end else begin
                s_p2_row_hist[rand_sonar_p2_row]++;
            end
        end

        // check no histogram bins are starved or overly skewed
        for (i = 1; i <= 4; i++) begin
            if (card_hist[i] < 700 || card_hist[i] > 1400) begin
                $error("card_hist[%0d] skewed: %0d", i, card_hist[i]);
                err_cnt++;
            end
        end

        for (i = 0; i <= 1; i++) begin
            if (coin_hist[i] < 1700 || coin_hist[i] > 2400) begin
                $error("coin_hist[%0d] skewed: %0d", i, coin_hist[i]);
                err_cnt++;
            end
        end

        for (i = 0; i <= 2; i++) begin
            if (ship_p1_hist[i] < 1000 || ship_p1_hist[i] > 1750) begin
                $error("ship_p1_hist[%0d] skewed: %0d", i, ship_p1_hist[i]);
                err_cnt++;
            end
            if (ship_p2_hist[i] < 1000 || ship_p2_hist[i] > 1750) begin
                $error("ship_p2_hist[%0d] skewed: %0d", i, ship_p2_hist[i]);
                err_cnt++;
            end
        end

        // p1 and p2 ship picks should be roughly uncorrelated (~1/3 match rate)
        if (same_ship_cnt < 1000 || same_ship_cnt > 1800) begin
            $error("P1/P2 ship picks appear correlated: same_cnt=%0d / 4096", same_ship_cnt);
            err_cnt++;
        end

        for (i = 7; i <= 12; i++) begin
            if (s_p1_col_hist[i] < 450 || s_p1_col_hist[i] > 950) begin
                $error("s_p1_col_hist[%0d] skewed: %0d", i, s_p1_col_hist[i]);
                err_cnt++;
            end
        end

        for (i = 0; i <= 5; i++) begin
            if (s_p2_col_hist[i] < 450 || s_p2_col_hist[i] > 950) begin
                $error("s_p2_col_hist[%0d] skewed: %0d", i, s_p2_col_hist[i]);
                err_cnt++;
            end
        end

        for (i = 0; i <= 6; i++) begin
            if (s_p1_row_hist[i] < 350 || s_p1_row_hist[i] > 850) begin
                $error("s_p1_row_hist[%0d] skewed: %0d", i, s_p1_row_hist[i]);
                err_cnt++;
            end
            if (s_p2_row_hist[i] < 350 || s_p2_row_hist[i] > 850) begin
                $error("s_p2_row_hist[%0d] skewed: %0d", i, s_p2_row_hist[i]);
                err_cnt++;
            end
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_lfsr_prng (cards=%0d/%0d/%0d/%0d, ships_p1=%0d/%0d/%0d, same_ship=%0d/4096)",
                card_hist[1], card_hist[2], card_hist[3], card_hist[4],
                ship_p1_hist[0], ship_p1_hist[1], ship_p1_hist[2], same_ship_cnt);
        end else begin
            $fatal(1, "FAIL: tb_lfsr_prng (%0d errors)", err_cnt);
        end

        $finish;
    end

endmodule