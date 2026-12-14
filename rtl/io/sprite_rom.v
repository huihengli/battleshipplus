`timescale 1ns / 1ps
`default_nettype none

// module:  sprite_rom
// author:  Huiheng (5697826), Antoine (5588504)
// purpose: 2-bit-per-pixel indexed sprite rom for the vga info bar;
//          stores a 16x8 warship (spr_id=0) and 16x16 naval anchor crest (spr_id=1)

module sprite_rom (
    input wire spr_id, // 0 = 16x8 warship, 1 = 16x16 naval anchor crest
    input wire [3:0] row, // 0..7 (warship) or 0..15 (anchor)
    input wire [3:0] col, // 0..15 left to right (pass 15-col to mirror)
    output wire [1:0] px_idx // 0=transparent, 1=hull, 2=highlight, 3=accent
);

    // 16 pixels x 2 bits per row: [31:30] = col 0 .. [1:0] = col 15
    reg [31:0] row_data;

    always @(*) begin
        row_data = 32'd0;
        if (!spr_id) begin
            // 16x8 warship silhouette facing east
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
            // 16x16 naval anchor crest
            case (row)
                4'd0: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd3,2'd3, 2'd3,2'd3,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd1: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd3,2'd2,2'd0, 2'd0,2'd2,2'd3,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd2: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd3,2'd2,2'd0, 2'd0,2'd2,2'd3,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd3: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd3,2'd3, 2'd3,2'd3,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd4: row_data = {2'd0,2'd0,2'd0,2'd2, 2'd2,2'd2,2'd2,2'd3, 2'd3,2'd2,2'd2,2'd2, 2'd2,2'd0,2'd0,2'd0};
                4'd5: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd6: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd7: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd8: row_data = {2'd0,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd0};
                4'd9: row_data = {2'd0,2'd2,2'd0,2'd0, 2'd0,2'd0,2'd0,2'd3, 2'd3,2'd0,2'd0,2'd0, 2'd0,2'd0,2'd2,2'd0};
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

`default_nettype wire
