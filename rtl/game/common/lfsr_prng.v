`timescale 1ns / 1ps
`default_nettype none

// module:  lfsr_prng
// author:  Antoine (5588504)
// purpose: 32-bit maximal-length lfsr prng (poly x^32 + x^22 + x^2 + x + 1);
//          includes entropy mixing, zero-lockup guard, and mapped outputs for master skills

module lfsr_prng #(
    parameter [31:0] INIT_SEED = 32'hACE1_BEEF
)(
    input wire clk,
    input wire rst_n,
    input wire enable, // 1 = advance lfsr every clock
    input wire mix_en, // 1-cycle strobe to xor external entropy
    input wire [7:0] mix_data, // scancode or cycle-counter slice

    output wire [15:0] rand_val, // raw 16-bit random value
    output wire [2:0] rand_card, // 1..4 (SKILL_SHOVE .. SKILL_SONAR)
    output wire rand_coin, // 0..1 (for freeze p1 vs p2)
    output wire [1:0] rand_dir_p1, // 0..3 (n/s/e/w for p1 shove)
    output wire [1:0] rand_dir_p2, // 0..3 (n/s/e/w for p2 shove)
    output wire [1:0] rand_ship_p1, // 0..2 (bb/cr/pb for p1 skills)
    output wire [1:0] rand_ship_p2, // 0..2 (bb/cr/pb for p2 skills)
    output wire [3:0] rand_sonar_p1_col, // 7..12 (p1 scans p2's half)
    output wire [2:0] rand_sonar_p1_row, // 0..6
    output wire [3:0] rand_sonar_p2_col, // 0..5 (p2 scans p1's half)
    output wire [2:0] rand_sonar_p2_row // 0..6
);

    reg [31:0] lfsr_reg;

    wire feedback = lfsr_reg[31] ^ lfsr_reg[21] ^ lfsr_reg[1] ^ lfsr_reg[0];
    wire [31:0] shifted = {lfsr_reg[30:0], feedback};
    wire [31:0] mixed = mix_en ? (shifted ^ {24'd0, mix_data}) : shifted;

    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr_reg <= (INIT_SEED == 32'd0) ? 32'hACE1_BEEF : INIT_SEED;
        end else if (enable || mix_en) begin
            // guard against all-zero lockup state
            lfsr_reg <= (mixed == 32'd0) ? 32'hACE1_BEEF : mixed;
        end
    end

    // map 6-bit value (0..63) nearly uniformly to 0..2 (bins: 21, 21, 21 + 1)
    function [1:0] map_0_to_2;
        input [5:0] v;
        begin
            if (v < 6'd21) begin
                map_0_to_2 = 2'd0;
            end else if (v < 6'd42) begin
                map_0_to_2 = 2'd1;
            end else if (v < 6'd63) begin
                map_0_to_2 = 2'd2;
            end else begin
                map_0_to_2 = 2'd0;
            end
        end
    endfunction

    // map 6-bit value (0..63) nearly uniformly to 0..5 (bins: 11, 11, 10, 11, 10, 11)
    function [2:0] map_0_to_5;
        input [5:0] v;
        begin
            if (v < 6'd11) begin
                map_0_to_5 = 3'd0;
            end else if (v < 6'd22) begin
                map_0_to_5 = 3'd1;
            end else if (v < 6'd32) begin
                map_0_to_5 = 3'd2;
            end else if (v < 6'd43) begin
                map_0_to_5 = 3'd3;
            end else if (v < 6'd53) begin
                map_0_to_5 = 3'd4;
            end else begin
                map_0_to_5 = 3'd5;
            end
        end
    endfunction

    // map 6-bit value (0..63) nearly uniformly to 0..6 (bins: 9 each + 1)
    function [2:0] map_0_to_6;
        input [5:0] v;
        begin
            if (v < 6'd9) begin
                map_0_to_6 = 3'd0;
            end else if (v < 6'd18) begin
                map_0_to_6 = 3'd1;
            end else if (v < 6'd27) begin
                map_0_to_6 = 3'd2;
            end else if (v < 6'd36) begin
                map_0_to_6 = 3'd3;
            end else if (v < 6'd45) begin
                map_0_to_6 = 3'd4;
            end else if (v < 6'd54) begin
                map_0_to_6 = 3'd5;
            end else if (v < 6'd63) begin
                map_0_to_6 = 3'd6;
            end else begin
                map_0_to_6 = 3'd0;
            end
        end
    endfunction

    assign rand_val = lfsr_reg[15:0];
    assign rand_card = {1'b0, lfsr_reg[1:0]} + 3'd1; // 1..4
    assign rand_coin = lfsr_reg[2];
    assign rand_dir_p1 = lfsr_reg[4:3];
    assign rand_dir_p2 = lfsr_reg[6:5];

    // use distinct bit slices so p1 and p2 get independent picks in the same cycle
    assign rand_ship_p1 = map_0_to_2(lfsr_reg[12:7]);
    assign rand_ship_p2 = map_0_to_2(lfsr_reg[18:13]);

    assign rand_sonar_p1_col = {1'b0, map_0_to_5(lfsr_reg[13:8])} + 4'd7; // 7..12
    assign rand_sonar_p1_row = map_0_to_6(lfsr_reg[19:14]); // 0..6
    assign rand_sonar_p2_col = {1'b0, map_0_to_5(lfsr_reg[25:20])}; // 0..5
    assign rand_sonar_p2_row = map_0_to_6(lfsr_reg[31:26]); // 0..6

endmodule

`default_nettype wire
