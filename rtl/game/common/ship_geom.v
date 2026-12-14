`timescale 1ns / 1ps
`default_nettype none

// module:  ship_geom
// author:  Antoine (5588504)
// purpose: combinational ship footprint expander, half-board bounds checker,
//          and single-tile hit / segment-index resolver

module ship_geom (
    input wire owner_p2, // 0 = p1 half (cols 0..6), 1 = p2 half (cols 7..13)
    input wire [1:0] ship_idx, // 0 = bb (len 3), 1 = cr (len 2), 2 = pb (len 2)
    input wire [3:0] bow_col, // 0..13
    input wire [2:0] bow_row, // 0..7
    input wire [1:0] dir, // 0 = E, 1 = S, 2 = W, 3 = N

    // optional tile query (for shot resolution, sonar scan, or vga rendering)
    input wire [3:0] qry_col,
    input wire [2:0] qry_row,

    output reg [1:0] ship_len,
    output reg seg2_en, // 1 for length-3 bb, 0 for length-2 cr/pb
    output wire [3:0] c0,
    output wire [2:0] r0,
    output wire [3:0] c1,
    output wire [2:0] r1,
    output wire [3:0] c2,
    output wire [2:0] r2,
    output wire in_bounds,
    output reg qry_hit,
    output reg [1:0] qry_seg
);

    `include "game_defs.vh"

    // 5-bit signed coords avoid overflow/wraparound in all directions
    reg signed [4:0] sc0, sc1, sc2;
    reg signed [4:0] sr0, sr1, sr2;

    wire signed [4:0] col_min = owner_p2 ? 5'sd7 : 5'sd0;
    wire signed [4:0] col_max = owner_p2 ? 5'sd13 : 5'sd6;

    wire idx_valid = (ship_idx == SHIP_BB) || (ship_idx == SHIP_CR) || (ship_idx == SHIP_PB);

    always @(*) begin
        if (ship_idx == SHIP_BB) begin
            ship_len = 2'd3;
            seg2_en = 1'b1;
        end else if ((ship_idx == SHIP_CR) || (ship_idx == SHIP_PB)) begin
            ship_len = 2'd2;
            seg2_en = 1'b0;
        end else begin
            ship_len = 2'd0;
            seg2_en = 1'b0;
        end

        sc0 = {1'b0, bow_col};
        sr0 = {2'b00, bow_row};

        case (dir)
            DIR_E: begin
                sc1 = sc0 + 5'sd1;
                sc2 = sc0 + 5'sd2;
                sr1 = sr0;
                sr2 = sr0;
            end
            DIR_S: begin
                sc1 = sc0;
                sc2 = sc0;
                sr1 = sr0 + 5'sd1;
                sr2 = sr0 + 5'sd2;
            end
            DIR_W: begin
                sc1 = sc0 - 5'sd1;
                sc2 = sc0 - 5'sd2;
                sr1 = sr0;
                sr2 = sr0;
            end
            DIR_N: begin
                sc1 = sc0;
                sc2 = sc0;
                sr1 = sr0 - 5'sd1;
                sr2 = sr0 - 5'sd2;
            end
            default: begin
                sc1 = sc0;
                sc2 = sc0;
                sr1 = sr0;
                sr2 = sr0;
            end
        endcase
    end

    wire seg0_ok = (sc0 >= col_min) && (sc0 <= col_max) && (sr0 >= 5'sd0) && (sr0 <= 5'sd7);
    wire seg1_ok = (sc1 >= col_min) && (sc1 <= col_max) && (sr1 >= 5'sd0) && (sr1 <= 5'sd7);
    wire seg2_ok = (sc2 >= col_min) && (sc2 <= col_max) && (sr2 >= 5'sd0) && (sr2 <= 5'sd7);

    assign in_bounds = idx_valid && seg0_ok && seg1_ok && (!seg2_en || seg2_ok);

    assign c0 = sc0[3:0];
    assign r0 = sr0[2:0];
    assign c1 = sc1[3:0];
    assign r1 = sr1[2:0];
    assign c2 = sc2[3:0];
    assign r2 = sr2[2:0];

    always @(*) begin
        qry_hit = 1'b0;
        qry_seg = 2'd0;

        if (in_bounds) begin
            if ((qry_col == c0) && (qry_row == r0)) begin
                qry_hit = 1'b1;
                qry_seg = 2'd0;
            end else if ((qry_col == c1) && (qry_row == r1)) begin
                qry_hit = 1'b1;
                qry_seg = 2'd1;
            end else if (seg2_en && (qry_col == c2) && (qry_row == r2)) begin
                qry_hit = 1'b1;
                qry_seg = 2'd2;
            end
        end
    end

endmodule

`default_nettype wire
