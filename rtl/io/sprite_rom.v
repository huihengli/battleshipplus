`timescale 1ns / 1ps

// module: sprite_rom
// purpose: combinational 2-bit-per-pixel (4-color indexed palette) pixel-art bitmap
//          sprite ROM for the BattleshipPlus ES2E3 Info Bar.
//          supports:
//            - spr_id = 0 (SPR_WARSHIP): 16x8 naval warship sprite (rendered 2x = 32x16 px)
//            - spr_id = 1 (SPR_ANCHOR) : 16x16 Group O naval anchor crest (1x = 16x16 px)
//          pixel color index encoding:
//            2'd0 = transparent (background shows through)
//            2'd1 = primary hull / body color
//            2'd2 = bright highlight / superstructure / porthole
//            2'd3 = gold / beacon / cannon accent

module sprite_rom (
    input  wire       spr_id,  // 0 = 16x8 warship, 1 = 16x16 naval anchor crest
    input  wire [3:0] row,     // 0..7 (warship) or 0..15 (anchor)
    input  wire [3:0] col,     // 0..15 (left to right; caller can pass 4'd15-col to mirror)
    output wire [1:0] px_idx   // 2-bit palette index (0 = transparent)
);

    reg [31:0] row_data; // 16 pixels x 2 bits (MSB pair [31:30] = col 0, LSB pair [1:0] = col 15)

    always @(*) begin
        row_data = 32'd0;
        if (!spr_id) begin
            // 16x8 Battleship silhouette (facing East: stern left, pointed bow right)
            case (row[2:0])
                3'd0: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                3'd1: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd2,2'd2, 2'd2,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                3'd2: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd1,2'd2,2'd2, 2'd1,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                3'd3: row_data = {2'd0,2'd0,2'd0,2'd2, 2'd2,2'd1,2'd1,2'd2, 2'd1,2'd1,2'd3,2'd3, 2'd0,2'd0,2'd0,2'd0};
                3'd4: row_data = {2'd0,2'd2,2'd1,2'd1, 2'd1,2'd1,2'd1,2'd1, 2'd1,2'd1,2'd1,2'd1, 2'd1,2'd2,2'd2,2'd0};
                3'd5: row_data = {2'd1,2'd1,2'd1,2'd1, 2'd2,2'd1,2'd1,2'd2, 2'd1,2'd1,2'd2,2'd1, 2'd1,2'd1,2'd1,2'd2};
                3'd6: row_data = {2'd0,2'd1,2'd1,2'd1, 2'd1,2'd1,2'd1,2'd1, 2'd1,2'd1,2'd1,2'd1, 2'd1,2'd1,2'd1,2'd0};
                3'd7: row_data = {2'd0,2'd0,2'd1,2'd1, 2'd1,2'd1,2'd1,2'd1, 2'd1,2'd1,2'd1,2'd1, 2'd1,2'd1,2'd0,2'd0};
                default: row_data = 32'd0;
            endcase
        end else begin
            // 16x16 Naval Anchor Crest
            case (row)
                4'd0:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd3,2'd3, 2'd3,2'd3,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd1:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd3,2'd2,2'd0, 2'd0,2'd2,2'd3,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd2:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd3,2'd2,2'd0, 2'd0,2'd2,2'd3,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd3:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd3,2'd3, 2'd3,2'd3,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd4:  row_data = {2'd0,2'd0,2'd0,2'd2, 2'd2,2'd2,2'd2,2'd3, 2'd3,2'd2,2'd2,2'd2, 2'd2,2'd0,2'd0,2'd0};
                4'd5:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd6:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd7:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd8:  row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd9:  row_data = {2'd0,2'd2,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd2,2'd0};
                4'd10: row_data = {2'd2,2'd2,2'd2,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd2,2'd2,2'd2};
                4'd11: row_data = {2'd0,2'd2,2'd3,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd3,2'd2,2'd0};
                4'd12: row_data = {2'd0,2'd0,2'd3,2'd3, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd3,2'd3,2'd0,2'd0};
                4'd13: row_data = {2'd0,2'd0,2'd0,2'd3, 2'd3,2'd3,2'd0,2'd3, 2'd3,2'd0,2'd3,2'd3, 2'd3,2'd0,2'd0,2'd0};
                4'd14: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd3,2'd3,2'd3, 2'd3,2'd3,2'd3,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd15: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                default: row_data = 32'd0;
            endcase
        end
    end

    wire [4:0] bit_pos = {4'd15 - col, 1'b0}; // col 0 -> [31:30], col 15 -> [1:0]
    assign px_idx = row_data[bit_pos +: 2];

endmodule
