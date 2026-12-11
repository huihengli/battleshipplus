`timescale 1ns / 1ps

// module: rgb_status_leds
// purpose: PWM-dimmed dual RGB status LED controller for Nexys 4 DDR (LD16 & LD17).
//          uses a 25% PWM duty cycle (~1.5 kHz at 100 MHz) so colors stay vivid
//          without saturating cameras or eyes, plus a ~2 Hz blink bit for alerts.
//
//          LD16 (Turn / Ready / Impact indicator):
//            - Red (solid)     : placement blocked / ship hit flash
//            - Green / Amber   : Victory celebratory pulse
//            - MENU            : Master = Green (both links OK) / blinking Red;
//                                Slave  = Blue (P1) or Red (P2) standby if linked
//            - PLACEMENT       : Green when Ready (or both ready on Master), Amber while placing
//            - BATTLE          : Master = Blue (P1 turn) / Red (P2 turn);
//                                Slave  = Green (your turn) / Amber (waiting)
//
//          LD17 (Link / Freeze / Skill indicator):
//            - Blinking Red    : inter-board link fault
//            - Pulsing Cyan    : Freeze active on this board (or either player on Master)
//            - Purple          : skill card ready (Master) or active skill/sonar event (Slave)
//            - Off             : nominal idle

module rgb_status_leds #(
    parameter [0:0]   VIEW_MASTER = 1'b0,
    parameter [0:0]   IS_P2       = 1'b0,
    parameter integer PWM_DUTY    = 4,   // out of 16 -> 25% brightness
    parameter integer BLINK_BIT   = 24   // ~3 Hz toggle at 100 MHz
)(
    input  wire       clk,
    input  wire       rst_n,

    input  wire [1:0] screen,
    input  wire [1:0] turn,
    input  wire       link_ok,
    input  wire       ready_ok,     // Slave: local_ready; Master: p1_ready && p2_ready
    input  wire       frozen,       // Slave: own freeze;  Master: freeze_p1 || freeze_p2
    input  wire       skill_active, // Slave: banner|sonar; Master: slot0/1 non-empty
    input  wire       alert_flash,  // hit_flash | place_err_flash

    output wire       led16_r,
    output wire       led16_g,
    output wire       led16_b,
    output wire       led17_r,
    output wire       led17_g,
    output wire       led17_b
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
    wire blink  = div_cnt[BLINK_BIT];

    wire my_turn = (turn == (IS_P2 ? TURN_P2 : TURN_P1));

    // RGB color encodings: {R, G, B}
    localparam [2:0] RGB_OFF    = 3'b000;
    localparam [2:0] RGB_RED    = 3'b100;
    localparam [2:0] RGB_GREEN  = 3'b010;
    localparam [2:0] RGB_BLUE   = 3'b001;
    localparam [2:0] RGB_AMBER  = 3'b110;
    localparam [2:0] RGB_CYAN   = 3'b011;
    localparam [2:0] RGB_PURPLE = 3'b101;

    reg [2:0] col16;
    reg [2:0] col17;

    always @(*) begin
        // LD16: Turn / Ready / Flash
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
                        col16 = (turn == TURN_P1) ? RGB_BLUE :
                                ((turn == TURN_P2) ? RGB_RED : RGB_OFF);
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

        // LD17: Link / Freeze / Skill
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
