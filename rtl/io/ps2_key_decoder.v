`timescale 1ns / 1ps
`default_nettype none

// module:  ps2_key_decoder
// author:  Huiheng (5697826)
// purpose: ps/2 scancode set 2 decoder with make/break (0xF0) and extended (0xE0) handling;
//          tracks held keys to block typematic repeats and emits 1-cycle game control pulses

module ps2_key_decoder (
    input wire clk,
    input wire rst_n,

    input wire [7:0] scancode,
    input wire sc_valid, // 1-cycle pulse from ps2_rx
    input wire sc_err, // 1-cycle error pulse from ps2_rx

    // 1-cycle key-press pulses (active high on initial press only)
    output reg key_up, // w or up arrow
    output reg key_dn, // s or down arrow
    output reg key_lt, // a or left arrow
    output reg key_rt, // d or right arrow
    output reg key_rot, // r
    output reg key_sel1, // '1'
    output reg key_sel2, // '2'
    output reg key_sel3, // '3'
    output reg key_tab, // tab
    output reg key_ok, // space or enter (main / numpad)
    output reg key_mode, // m
    output reg key_esc, // esc

    // diagnostics and entropy helper outputs
    output wire any_key_pulse,
    output reg [7:0] last_scancode
);

    // ps/2 scancode set 2 constants
    localparam [7:0] SC_EXT = 8'hE0;
    localparam [7:0] SC_BREAK = 8'hF0;

    localparam [7:0] SC_W = 8'h1D;
    localparam [7:0] SC_S = 8'h1B;
    localparam [7:0] SC_A = 8'h1C;
    localparam [7:0] SC_D = 8'h23;
    localparam [7:0] SC_R = 8'h2D;
    localparam [7:0] SC_1 = 8'h16;
    localparam [7:0] SC_2 = 8'h1E;
    localparam [7:0] SC_3 = 8'h26;
    localparam [7:0] SC_TAB = 8'h0D;
    localparam [7:0] SC_SPACE = 8'h29;
    localparam [7:0] SC_ENTER = 8'h5A;
    localparam [7:0] SC_M = 8'h3A;
    localparam [7:0] SC_ESC = 8'h76;

    // extended (0xE0) arrow scancodes
    localparam [7:0] SC_UP = 8'h75;
    localparam [7:0] SC_DN = 8'h72;
    localparam [7:0] SC_LT = 8'h6B;
    localparam [7:0] SC_RT = 8'h74;

    // physical key held-state bitmap indices (18 distinct physical keys)
    localparam [4:0] HK_W = 5'd0;
    localparam [4:0] HK_S = 5'd1;
    localparam [4:0] HK_A = 5'd2;
    localparam [4:0] HK_D = 5'd3;
    localparam [4:0] HK_UP = 5'd4;
    localparam [4:0] HK_DN = 5'd5;
    localparam [4:0] HK_LT = 5'd6;
    localparam [4:0] HK_RT = 5'd7;
    localparam [4:0] HK_R = 5'd8;
    localparam [4:0] HK_1 = 5'd9;
    localparam [4:0] HK_2 = 5'd10;
    localparam [4:0] HK_3 = 5'd11;
    localparam [4:0] HK_TAB = 5'd12;
    localparam [4:0] HK_SPACE = 5'd13;
    localparam [4:0] HK_ENTER = 5'd14;
    localparam [4:0] HK_KP_ENT = 5'd15;
    localparam [4:0] HK_M = 5'd16;
    localparam [4:0] HK_ESC = 5'd17;

    reg ext_flag;
    reg brk_flag;
    reg [17:0] key_held;

    // combinational scancode matcher
    reg match_valid;
    reg [4:0] match_hk;

    always @(*) begin
        match_valid = 1'b0;
        match_hk = 5'd0;

        if (!ext_flag) begin
            case (scancode)
                SC_W: begin
                    match_valid = 1'b1;
                    match_hk = HK_W;
                end
                SC_S: begin
                    match_valid = 1'b1;
                    match_hk = HK_S;
                end
                SC_A: begin
                    match_valid = 1'b1;
                    match_hk = HK_A;
                end
                SC_D: begin
                    match_valid = 1'b1;
                    match_hk = HK_D;
                end
                SC_R: begin
                    match_valid = 1'b1;
                    match_hk = HK_R;
                end
                SC_1: begin
                    match_valid = 1'b1;
                    match_hk = HK_1;
                end
                SC_2: begin
                    match_valid = 1'b1;
                    match_hk = HK_2;
                end
                SC_3: begin
                    match_valid = 1'b1;
                    match_hk = HK_3;
                end
                SC_TAB: begin
                    match_valid = 1'b1;
                    match_hk = HK_TAB;
                end
                SC_SPACE: begin
                    match_valid = 1'b1;
                    match_hk = HK_SPACE;
                end
                SC_ENTER: begin
                    match_valid = 1'b1;
                    match_hk = HK_ENTER;
                end
                SC_M: begin
                    match_valid = 1'b1;
                    match_hk = HK_M;
                end
                SC_ESC: begin
                    match_valid = 1'b1;
                    match_hk = HK_ESC;
                end
                default: ;
            endcase
        end else begin
            case (scancode)
                SC_UP: begin
                    match_valid = 1'b1;
                    match_hk = HK_UP;
                end
                SC_DN: begin
                    match_valid = 1'b1;
                    match_hk = HK_DN;
                end
                SC_LT: begin
                    match_valid = 1'b1;
                    match_hk = HK_LT;
                end
                SC_RT: begin
                    match_valid = 1'b1;
                    match_hk = HK_RT;
                end
                SC_ENTER: begin
                    match_valid = 1'b1;
                    match_hk = HK_KP_ENT;
                end
                default: ;
            endcase
        end
    end

    assign any_key_pulse = key_up | key_dn | key_lt | key_rt | key_rot |
                           key_sel1 | key_sel2 | key_sel3 | key_tab |
                           key_ok | key_mode | key_esc;

    always @(posedge clk) begin
        if (!rst_n) begin
            ext_flag <= 1'b0;
            brk_flag <= 1'b0;
            key_held <= 18'd0;
            last_scancode <= 8'd0;

            key_up <= 1'b0;
            key_dn <= 1'b0;
            key_lt <= 1'b0;
            key_rt <= 1'b0;
            key_rot <= 1'b0;
            key_sel1 <= 1'b0;
            key_sel2 <= 1'b0;
            key_sel3 <= 1'b0;
            key_tab <= 1'b0;
            key_ok <= 1'b0;
            key_mode <= 1'b0;
            key_esc <= 1'b0;
        end else begin
            // default all 1-cycle pulses low
            key_up <= 1'b0;
            key_dn <= 1'b0;
            key_lt <= 1'b0;
            key_rt <= 1'b0;
            key_rot <= 1'b0;
            key_sel1 <= 1'b0;
            key_sel2 <= 1'b0;
            key_sel3 <= 1'b0;
            key_tab <= 1'b0;
            key_ok <= 1'b0;
            key_mode <= 1'b0;
            key_esc <= 1'b0;

            if (sc_err) begin
                // clear prefix flags and held-key map so a corrupted break byte never sticks a key
                ext_flag <= 1'b0;
                brk_flag <= 1'b0;
                key_held <= 18'd0;
            end else if (sc_valid) begin
                last_scancode <= scancode;

                if (scancode == SC_EXT) begin
                    ext_flag <= 1'b1;
                end else if (scancode == SC_BREAK) begin
                    brk_flag <= 1'b1;
                end else begin
                    // final scancode byte consumes prefix flags
                    ext_flag <= 1'b0;
                    brk_flag <= 1'b0;

                    if (match_valid) begin
                        if (brk_flag) begin
                            // key release allows next press
                            key_held[match_hk] <= 1'b0;
                        end else if (!key_held[match_hk]) begin
                            // fresh make press (ignores held typematic repeats)
                            key_held[match_hk] <= 1'b1;
                            case (match_hk)
                                HK_W, HK_UP: key_up <= 1'b1;
                                HK_S, HK_DN: key_dn <= 1'b1;
                                HK_A, HK_LT: key_lt <= 1'b1;
                                HK_D, HK_RT: key_rt <= 1'b1;
                                HK_R: key_rot <= 1'b1;
                                HK_1: key_sel1 <= 1'b1;
                                HK_2: key_sel2 <= 1'b1;
                                HK_3: key_sel3 <= 1'b1;
                                HK_TAB: key_tab <= 1'b1;
                                HK_SPACE, HK_ENTER, HK_KP_ENT: key_ok <= 1'b1;
                                HK_M: key_mode <= 1'b1;
                                HK_ESC: key_esc <= 1'b1;
                                default: ;
                            endcase
                        end
                    end
                end
            end
        end
    end

endmodule

`default_nettype wire
