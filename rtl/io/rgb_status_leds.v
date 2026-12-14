`timescale 1ns / 1ps
`default_nettype none

// module:  rgb_status_leds
// author:  Kuku Dompreh (5707231), Huiheng (5697826)
// purpose: pwm-dimmed dual rgb status led controller for nexys 4 ddr (ld16 and ld17);
//          uses 25% duty pwm so colours stay readable and a ~3 Hz blink for alerts

module rgb_status_leds #(
    parameter [0:0] VIEW_MASTER = 1'b0,
    parameter [0:0] IS_P2 = 1'b0,
    parameter integer PWM_DUTY = 4, // out of 16 -> 25% brightness
    parameter integer BLINK_BIT = 24 // ~3 Hz toggle at 100 MHz
)(
    input wire clk,
    input wire rst_n,

    input wire [1:0] screen,
    input wire [1:0] turn,
    input wire link_ok,
    input wire ready_ok, // slave: local_ready; master: p1_ready && p2_ready
    input wire frozen, // slave: own freeze; master: freeze_p1 || freeze_p2
    input wire skill_active, // slave: banner or sonar; master: slot0/1 non-empty
    input wire alert_flash, // hit_flash or place_err_flash

    output wire led16_r,
    output wire led16_g,
    output wire led16_b,
    output wire led17_r,
    output wire led17_g,
    output wire led17_b
);

    `include "game_defs.vh"

    reg [25:0] div_cnt;
    always @(posedge clk) begin
        if (!rst_n) begin
            div_cnt <= 26'd0;
        end else begin
            div_cnt <= div_cnt + 26'd1;
        end
    end

    wire pwm_on = ({1'b0, div_cnt[15:12]} < PWM_DUTY[4:0]);
    wire blink = div_cnt[BLINK_BIT];

    wire my_turn = (turn == (IS_P2 ? TURN_P2 : TURN_P1));

    // rgb colour encodings: {r, g, b}
    localparam [2:0] RGB_OFF = 3'b000;
    localparam [2:0] RGB_RED = 3'b100;
    localparam [2:0] RGB_GREEN = 3'b010;
    localparam [2:0] RGB_BLUE = 3'b001;
    localparam [2:0] RGB_AMBER = 3'b110;
    localparam [2:0] RGB_CYAN = 3'b011;
    localparam [2:0] RGB_PURPLE = 3'b101;

    reg [2:0] col16;
    reg [2:0] col17;

    always @(*) begin
        // ld16: turn, ready, or alert flash
        if (alert_flash) begin
            col16 = RGB_RED;
        end else begin
            case (screen)
                SCR_MENU: begin
                    if (VIEW_MASTER) begin
                        col16 = link_ok ? RGB_GREEN : (blink ? RGB_RED : RGB_OFF);
                    end else begin
                        col16 = link_ok ? (IS_P2 ? RGB_RED : RGB_BLUE) : RGB_OFF;
                    end
                end
                SCR_PLACEMENT: begin
                    col16 = ready_ok ? RGB_GREEN : RGB_AMBER;
                end
                SCR_BATTLE: begin
                    if (VIEW_MASTER) begin
                        if (turn == TURN_P1) begin
                            col16 = RGB_BLUE;
                        end else if (turn == TURN_P2) begin
                            col16 = RGB_RED;
                        end else begin
                            col16 = RGB_OFF;
                        end
                    end else begin
                        col16 = my_turn ? RGB_GREEN : RGB_AMBER;
                    end
                end
                default: begin
                    // SCR_VICTORY
                    col16 = blink ? RGB_GREEN : RGB_AMBER;
                end
            endcase
        end

        // ld17: link fault, freeze, or active skill
        if (!link_ok) begin
            col17 = blink ? RGB_RED : RGB_OFF;
        end else if (frozen) begin
            col17 = blink ? RGB_CYAN : RGB_BLUE;
        end else if (skill_active) begin
            col17 = RGB_PURPLE;
        end else begin
            col17 = RGB_OFF;
        end
    end

    assign led16_r = pwm_on & col16[2];
    assign led16_g = pwm_on & col16[1];
    assign led16_b = pwm_on & col16[0];

    assign led17_r = pwm_on & col17[2];
    assign led17_g = pwm_on & col17[1];
    assign led17_b = pwm_on & col17[0];

endmodule

`default_nettype wire
