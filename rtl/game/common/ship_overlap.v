`timescale 1ns / 1ps
`default_nettype none

// module:  ship_overlap
// author:  Antoine (5588504)
// purpose: combinational overlap checker between two expanded ship footprints;
//          takes segment outputs from two ship_geom instances

module ship_overlap (
    input wire [3:0] a_c0,
    input wire [2:0] a_r0,
    input wire [3:0] a_c1,
    input wire [2:0] a_r1,
    input wire [3:0] a_c2,
    input wire [2:0] a_r2,
    input wire a_seg2_en,

    input wire [3:0] b_c0,
    input wire [2:0] b_r0,
    input wire [3:0] b_c1,
    input wire [2:0] b_r1,
    input wire [3:0] b_c2,
    input wire [2:0] b_r2,
    input wire b_seg2_en,

    output wire overlap
);

    wire m00 = (a_c0 == b_c0) && (a_r0 == b_r0);
    wire m01 = (a_c0 == b_c1) && (a_r0 == b_r1);
    wire m02 = b_seg2_en && (a_c0 == b_c2) && (a_r0 == b_r2);

    wire m10 = (a_c1 == b_c0) && (a_r1 == b_r0);
    wire m11 = (a_c1 == b_c1) && (a_r1 == b_r1);
    wire m12 = b_seg2_en && (a_c1 == b_c2) && (a_r1 == b_r2);

    wire m20 = a_seg2_en && (a_c2 == b_c0) && (a_r2 == b_r0);
    wire m21 = a_seg2_en && (a_c2 == b_c1) && (a_r2 == b_r1);
    wire m22 = a_seg2_en && b_seg2_en && (a_c2 == b_c2) && (a_r2 == b_r2);

    assign overlap = m00 | m01 | m02 | m10 | m11 | m12 | m20 | m21 | m22;

endmodule

`default_nettype wire
