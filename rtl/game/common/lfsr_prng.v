`timescale 1ns / 1ps

// module: lfsr_prng
// purpose: 32-bit maximal-length LFSR PRNG (poly x^32 + x^22 + x^2 + x + 1)
//          with dynamic entropy mixing, lockup protection, and pre-mapped
//          uncorrelated random outputs for Master card draws and skills.

module lfsr_prng #(
    parameter [31:0] INIT_SEED = 32'hACE1_BEEF
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        enable,           // 1 = advance LFSR every clock
    input  wire        mix_en,           // 1-cycle strobe to XOR external entropy
    input  wire [7:0]  mix_data,         // e.g., scancode or cycle-counter slice

    output wire [15:0] rand_val,         // raw 16-bit random value
    output wire [2:0]  rand_card,        // 1..4 (SKILL_SHOVE .. SKILL_SONAR)
    output wire        rand_coin,        // 0..1 (for Freeze P1 vs P2)
    output wire [1:0]  rand_dir_p1,      // 0..3 (N/S/E/W for P1 Shove)
    output wire [1:0]  rand_dir_p2,      // 0..3 (N/S/E/W for P2 Shove)
    output wire [1:0]  rand_ship_p1,     // 0..2 (BB/CR/PB for P1 skills)
    output wire [1:0]  rand_ship_p2,     // 0..2 (BB/CR/PB for P2 skills)
    output wire [3:0]  rand_sonar_p1_col,// 7..12 (P1 scans P2's half H-N)
    output wire [2:0]  rand_sonar_p1_row,// 0..6
    output wire [3:0]  rand_sonar_p2_col,// 0..5  (P2 scans P1's half A-G)
    output wire [2:0]  rand_sonar_p2_row // 0..6
);

    reg [31:0] lfsr_reg;

    wire feedback = lfsr_reg[31] ^ lfsr_reg[21] ^ lfsr_reg[1] ^ lfsr_reg[0];
    wire [31:0] shifted = {lfsr_reg[30:0], feedback};
    wire [31:0] mixed   = mix_en ? (shifted ^ {24'd0, mix_data}) : shifted;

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
            if (v < 6'd21)      map_0_to_2 = 2'd0;
            else if (v < 6'd42) map_0_to_2 = 2'd1;
            else if (v < 6'd63) map_0_to_2 = 2'd2;
            else                map_0_to_2 = 2'd0;
        end
    endfunction

    // map 6-bit value (0..63) nearly uniformly to 0..5 (bins: 11,11,10,11,10,11)
    function [2:0] map_0_to_5;
        input [5:0] v;
        begin
            if (v < 6'd11)      map_0_to_5 = 3'd0;
            else if (v < 6'd22) map_0_to_5 = 3'd1;
            else if (v < 6'd32) map_0_to_5 = 3'd2;
            else if (v < 6'd43) map_0_to_5 = 3'd3;
            else if (v < 6'd53) map_0_to_5 = 3'd4;
            else                map_0_to_5 = 3'd5;
        end
    endfunction

    // map 6-bit value (0..63) nearly uniformly to 0..6 (bins: 9 each + 1)
    function [2:0] map_0_to_6;
        input [5:0] v;
        begin
            if (v < 6'd9)       map_0_to_6 = 3'd0;
            else if (v < 6'd18) map_0_to_6 = 3'd1;
            else if (v < 6'd27) map_0_to_6 = 3'd2;
            else if (v < 6'd36) map_0_to_6 = 3'd3;
            else if (v < 6'd45) map_0_to_6 = 3'd4;
            else if (v < 6'd54) map_0_to_6 = 3'd5;
            else if (v < 6'd63) map_0_to_6 = 3'd6;
            else                map_0_to_6 = 3'd0;
        end
    endfunction

    assign rand_val          = lfsr_reg[15:0];
    assign rand_card         = {1'b0, lfsr_reg[1:0]} + 3'd1; // 1..4
    assign rand_coin         = lfsr_reg[2];
    assign rand_dir_p1       = lfsr_reg[4:3];
    assign rand_dir_p2       = lfsr_reg[6:5];

    // use distinct bit slices so P1 and P2 receive independent choices in the same cycle
    assign rand_ship_p1      = map_0_to_2(lfsr_reg[12:7]);
    assign rand_ship_p2      = map_0_to_2(lfsr_reg[18:13]);

    assign rand_sonar_p1_col = {1'b0, map_0_to_5(lfsr_reg[13:8])}  + 4'd7; // 7..12
    assign rand_sonar_p1_row = map_0_to_6(lfsr_reg[19:14]);                // 0..6
    assign rand_sonar_p2_col = {1'b0, map_0_to_5(lfsr_reg[25:20])};        // 0..5
    assign rand_sonar_p2_row = map_0_to_6(lfsr_reg[31:26]);                // 0..6

endmodule
