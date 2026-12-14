`timescale 1ns / 1ps
`default_nettype none

// module:  font_5x7
// author:  Huiheng (5697826)
// purpose: combinational 5x7 bitmap font rom for vga hud and banners;
//          supports uppercase a-z, digits 0-9, and basic hud punctuation

module font_5x7 (
    input wire [6:0] ascii, // 7-bit ascii code
    input wire [2:0] row, // 0..6 (top to bottom)
    input wire [2:0] col, // 0..4 (left to right)
    output wire pixel // 1 = foreground pixel
);

    reg [4:0] row_bits;

    always @(*) begin
        row_bits = 5'b00000;
        case (ascii)
            // digits 0-9
            7'd48: case (row) // '0'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10011;
                3'd3: row_bits = 5'b10101;
                3'd4: row_bits = 5'b11001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd49: case (row) // '1'
                3'd0: row_bits = 5'b00100;
                3'd1: row_bits = 5'b01100;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00100;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd50: case (row) // '2'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b00001;
                3'd3: row_bits = 5'b00110;
                3'd4: row_bits = 5'b01000;
                3'd5: row_bits = 5'b10000;
                3'd6: row_bits = 5'b11111;
                default: row_bits = 5'b00000;
            endcase
            7'd51: case (row) // '3'
                3'd0: row_bits = 5'b11110;
                3'd1: row_bits = 5'b00001;
                3'd2: row_bits = 5'b00001;
                3'd3: row_bits = 5'b01110;
                3'd4: row_bits = 5'b00001;
                3'd5: row_bits = 5'b00001;
                3'd6: row_bits = 5'b11110;
                default: row_bits = 5'b00000;
            endcase
            7'd52: case (row) // '4'
                3'd0: row_bits = 5'b00010;
                3'd1: row_bits = 5'b00110;
                3'd2: row_bits = 5'b01010;
                3'd3: row_bits = 5'b10010;
                3'd4: row_bits = 5'b11111;
                3'd5: row_bits = 5'b00010;
                3'd6: row_bits = 5'b00010;
                default: row_bits = 5'b00000;
            endcase
            7'd53: case (row) // '5'
                3'd0: row_bits = 5'b11111;
                3'd1: row_bits = 5'b10000;
                3'd2: row_bits = 5'b11110;
                3'd3: row_bits = 5'b00001;
                3'd4: row_bits = 5'b00001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd54: case (row) // '6'
                3'd0: row_bits = 5'b00110;
                3'd1: row_bits = 5'b01000;
                3'd2: row_bits = 5'b10000;
                3'd3: row_bits = 5'b11110;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd55: case (row) // '7'
                3'd0: row_bits = 5'b11111;
                3'd1: row_bits = 5'b00001;
                3'd2: row_bits = 5'b00010;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b01000;
                3'd5: row_bits = 5'b01000;
                3'd6: row_bits = 5'b01000;
                default: row_bits = 5'b00000;
            endcase
            7'd56: case (row) // '8'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b01110;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd57: case (row) // '9'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b01111;
                3'd4: row_bits = 5'b00001;
                3'd5: row_bits = 5'b00010;
                3'd6: row_bits = 5'b01100;
                default: row_bits = 5'b00000;
            endcase

            // uppercase a-z
            7'd65: case (row) // 'A'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b11111;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd66: case (row) // 'B'
                3'd0: row_bits = 5'b11110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b11110;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b11110;
                default: row_bits = 5'b00000;
            endcase
            7'd67: case (row) // 'C'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10000;
                3'd3: row_bits = 5'b10000;
                3'd4: row_bits = 5'b10000;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd68: case (row) // 'D'
                3'd0: row_bits = 5'b11100;
                3'd1: row_bits = 5'b10010;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b10001;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10010;
                3'd6: row_bits = 5'b11100;
                default: row_bits = 5'b00000;
            endcase
            7'd69: case (row) // 'E'
                3'd0: row_bits = 5'b11111;
                3'd1: row_bits = 5'b10000;
                3'd2: row_bits = 5'b10000;
                3'd3: row_bits = 5'b11110;
                3'd4: row_bits = 5'b10000;
                3'd5: row_bits = 5'b10000;
                3'd6: row_bits = 5'b11111;
                default: row_bits = 5'b00000;
            endcase
            7'd70: case (row) // 'F'
                3'd0: row_bits = 5'b11111;
                3'd1: row_bits = 5'b10000;
                3'd2: row_bits = 5'b10000;
                3'd3: row_bits = 5'b11110;
                3'd4: row_bits = 5'b10000;
                3'd5: row_bits = 5'b10000;
                3'd6: row_bits = 5'b10000;
                default: row_bits = 5'b00000;
            endcase
            7'd71: case (row) // 'G'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10000;
                3'd3: row_bits = 5'b10111;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd72: case (row) // 'H'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b11111;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd73: case (row) // 'I'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b00100;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00100;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd74: case (row) // 'J'
                3'd0: row_bits = 5'b00111;
                3'd1: row_bits = 5'b00010;
                3'd2: row_bits = 5'b00010;
                3'd3: row_bits = 5'b00010;
                3'd4: row_bits = 5'b10010;
                3'd5: row_bits = 5'b10010;
                3'd6: row_bits = 5'b01100;
                default: row_bits = 5'b00000;
            endcase
            7'd75: case (row) // 'K'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b10010;
                3'd2: row_bits = 5'b10100;
                3'd3: row_bits = 5'b11000;
                3'd4: row_bits = 5'b10100;
                3'd5: row_bits = 5'b10010;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd76: case (row) // 'L'
                3'd0: row_bits = 5'b10000;
                3'd1: row_bits = 5'b10000;
                3'd2: row_bits = 5'b10000;
                3'd3: row_bits = 5'b10000;
                3'd4: row_bits = 5'b10000;
                3'd5: row_bits = 5'b10000;
                3'd6: row_bits = 5'b11111;
                default: row_bits = 5'b00000;
            endcase
            7'd77: case (row) // 'M'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b11011;
                3'd2: row_bits = 5'b10101;
                3'd3: row_bits = 5'b10101;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd78: case (row) // 'N'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b11001;
                3'd2: row_bits = 5'b10101;
                3'd3: row_bits = 5'b10011;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd79: case (row) // 'O'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b10001;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd80: case (row) // 'P'
                3'd0: row_bits = 5'b11110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b11110;
                3'd4: row_bits = 5'b10000;
                3'd5: row_bits = 5'b10000;
                3'd6: row_bits = 5'b10000;
                default: row_bits = 5'b00000;
            endcase
            7'd81: case (row) // 'Q'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b10001;
                3'd4: row_bits = 5'b10101;
                3'd5: row_bits = 5'b10010;
                3'd6: row_bits = 5'b01101;
                default: row_bits = 5'b00000;
            endcase
            7'd82: case (row) // 'R'
                3'd0: row_bits = 5'b11110;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b11110;
                3'd4: row_bits = 5'b10100;
                3'd5: row_bits = 5'b10010;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd83: case (row) // 'S'
                3'd0: row_bits = 5'b01111;
                3'd1: row_bits = 5'b10000;
                3'd2: row_bits = 5'b10000;
                3'd3: row_bits = 5'b01110;
                3'd4: row_bits = 5'b00001;
                3'd5: row_bits = 5'b00001;
                3'd6: row_bits = 5'b11110;
                default: row_bits = 5'b00000;
            endcase
            7'd84: case (row) // 'T'
                3'd0: row_bits = 5'b11111;
                3'd1: row_bits = 5'b00100;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00100;
                3'd6: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            7'd85: case (row) // 'U'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b10001;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd86: case (row) // 'V'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b10001;
                3'd4: row_bits = 5'b10001;
                3'd5: row_bits = 5'b01010;
                3'd6: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            7'd87: case (row) // 'W'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b10001;
                3'd3: row_bits = 5'b10101;
                3'd4: row_bits = 5'b10101;
                3'd5: row_bits = 5'b11011;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd88: case (row) // 'X'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b01010;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b01010;
                3'd5: row_bits = 5'b10001;
                3'd6: row_bits = 5'b10001;
                default: row_bits = 5'b00000;
            endcase
            7'd89: case (row) // 'Y'
                3'd0: row_bits = 5'b10001;
                3'd1: row_bits = 5'b10001;
                3'd2: row_bits = 5'b01010;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00100;
                3'd6: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            7'd90: case (row) // 'Z'
                3'd0: row_bits = 5'b11111;
                3'd1: row_bits = 5'b00001;
                3'd2: row_bits = 5'b00010;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b01000;
                3'd5: row_bits = 5'b10000;
                3'd6: row_bits = 5'b11111;
                default: row_bits = 5'b00000;
            endcase

            // punctuation
            7'd33: case (row) // '!'
                3'd0: row_bits = 5'b00100;
                3'd1: row_bits = 5'b00100;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00000;
                3'd6: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            7'd40: case (row) // '('
                3'd0: row_bits = 5'b00010;
                3'd1: row_bits = 5'b00100;
                3'd2: row_bits = 5'b01000;
                3'd3: row_bits = 5'b01000;
                3'd4: row_bits = 5'b01000;
                3'd5: row_bits = 5'b00100;
                3'd6: row_bits = 5'b00010;
                default: row_bits = 5'b00000;
            endcase
            7'd41: case (row) // ')'
                3'd0: row_bits = 5'b01000;
                3'd1: row_bits = 5'b00100;
                3'd2: row_bits = 5'b00010;
                3'd3: row_bits = 5'b00010;
                3'd4: row_bits = 5'b00010;
                3'd5: row_bits = 5'b00100;
                3'd6: row_bits = 5'b01000;
                default: row_bits = 5'b00000;
            endcase
            7'd43: case (row) // '+'
                3'd1: row_bits = 5'b00100;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b11111;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            7'd45: case (row) // '-'
                3'd3: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd46: case (row) // '.'
                3'd6: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            7'd47: case (row) // '/'
                3'd0: row_bits = 5'b00001;
                3'd1: row_bits = 5'b00010;
                3'd2: row_bits = 5'b00010;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b01000;
                3'd5: row_bits = 5'b01000;
                3'd6: row_bits = 5'b10000;
                default: row_bits = 5'b00000;
            endcase
            7'd58: case (row) // ':'
                3'd2: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            7'd60: case (row) // '<'
                3'd1: row_bits = 5'b00010;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b01000;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00010;
                default: row_bits = 5'b00000;
            endcase
            7'd62: case (row) // '>'
                3'd1: row_bits = 5'b01000;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b00010;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b01000;
                default: row_bits = 5'b00000;
            endcase
            7'd91: case (row) // '['
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b01000;
                3'd2: row_bits = 5'b01000;
                3'd3: row_bits = 5'b01000;
                3'd4: row_bits = 5'b01000;
                3'd5: row_bits = 5'b01000;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd93: case (row) // ']'
                3'd0: row_bits = 5'b01110;
                3'd1: row_bits = 5'b00010;
                3'd2: row_bits = 5'b00010;
                3'd3: row_bits = 5'b00010;
                3'd4: row_bits = 5'b00010;
                3'd5: row_bits = 5'b00010;
                3'd6: row_bits = 5'b01110;
                default: row_bits = 5'b00000;
            endcase
            7'd124: case (row) // '|'
                3'd0: row_bits = 5'b00100;
                3'd1: row_bits = 5'b00100;
                3'd2: row_bits = 5'b00100;
                3'd3: row_bits = 5'b00100;
                3'd4: row_bits = 5'b00100;
                3'd5: row_bits = 5'b00100;
                3'd6: row_bits = 5'b00100;
                default: row_bits = 5'b00000;
            endcase
            default: row_bits = 5'b00000; // space or unknown
        endcase
    end

    assign pixel = (col <= 3'd4) ? row_bits[3'd4 - col] : 1'b0;

endmodule

`default_nettype wire
