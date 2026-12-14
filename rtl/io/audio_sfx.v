`timescale 1ns / 1ps
`default_nettype none

// module:  audio_sfx
// author:  Huiheng (5697826), Antoine (5588504)
// purpose: open-drain pwm mono sound-effects synthesiser for nexys 4 ddr (AUD_PWM / AUD_SD);
//          plays short tone and lfsr noise effects on 1-cycle gameplay trigger pulses

module audio_sfx #(
    parameter integer TICK_DIV = 100_000, // 1 ms tick at 100 MHz
    parameter integer NOISE_DIV = 5_000 // ~20 kHz lfsr shift rate for audible explosion noise
)(
    input wire clk,
    input wire rst_n,
    input wire audio_en, // sw[0]: 1 = sound enabled, 0 = muted

    input wire sfx_click,
    input wire sfx_miss,
    input wire sfx_hit,
    input wire sfx_sunk,
    input wire sfx_skill,
    input wire sfx_win,
    input wire sfx_jam,

    output wire aud_pwm,
    output wire aud_sd
);

    localparam [2:0] ID_NONE = 3'd0;
    localparam [2:0] ID_CLICK = 3'd1;
    localparam [2:0] ID_MISS = 3'd2;
    localparam [2:0] ID_HIT = 3'd3;
    localparam [2:0] ID_SUNK = 3'd4;
    localparam [2:0] ID_SKILL = 3'd5;
    localparam [2:0] ID_WIN = 3'd6;
    localparam [2:0] ID_JAM = 3'd7;

    // half-period counts at 100 MHz (100_000_000 / (2 * freq))
    localparam [19:0] HP_1320HZ = 20'd37_879;
    localparam [19:0] HP_1046HZ = 20'd47_801;
    localparam [19:0] HP_880HZ = 20'd56_818;
    localparam [19:0] HP_784HZ = 20'd63_776;
    localparam [19:0] HP_659HZ = 20'd75_873;
    localparam [19:0] HP_523HZ = 20'd95_602;
    localparam [19:0] HP_440HZ = 20'd113_636;
    localparam [19:0] HP_330HZ = 20'd151_515;
    localparam [19:0] HP_220HZ = 20'd227_273;
    localparam [19:0] HP_160HZ = 20'd312_500;

    reg [2:0] active_id;
    reg [16:0] ms_div;
    reg [9:0] ms_rem;
    reg [9:0] ms_elapsed;
    reg [19:0] tone_cnt;
    reg tone_sq;
    reg [12:0] noise_div;
    reg [15:0] noise_lfsr;

    // select active tone half-period and noise mixing
    reg [19:0] cur_hp;
    reg use_noise;

    always @(*) begin
        cur_hp = HP_440HZ;
        use_noise = 1'b0;
        case (active_id)
            ID_CLICK: begin
                cur_hp = HP_880HZ;
            end
            ID_MISS: begin
                if (ms_elapsed < 10'd45) begin
                    cur_hp = HP_523HZ;
                end else if (ms_elapsed < 10'd95) begin
                    cur_hp = HP_330HZ;
                end else begin
                    cur_hp = HP_220HZ;
                end
            end
            ID_HIT: begin
                cur_hp = HP_160HZ;
                use_noise = (ms_elapsed < 10'd120);
            end
            ID_SUNK: begin
                if (ms_elapsed < 10'd120) begin
                    cur_hp = HP_440HZ;
                end else if (ms_elapsed < 10'd240) begin
                    cur_hp = HP_330HZ;
                end else begin
                    cur_hp = HP_220HZ;
                end
                use_noise = (ms_elapsed < 10'd80);
            end
            ID_SKILL: begin
                if (ms_elapsed < 10'd80) begin
                    cur_hp = HP_523HZ;
                end else if (ms_elapsed < 10'd160) begin
                    cur_hp = HP_659HZ;
                end else if (ms_elapsed < 10'd240) begin
                    cur_hp = HP_880HZ;
                end else begin
                    cur_hp = HP_1320HZ;
                end
            end
            ID_WIN: begin
                if (ms_elapsed < 10'd120) begin
                    cur_hp = HP_523HZ;
                end else if (ms_elapsed < 10'd240) begin
                    cur_hp = HP_659HZ;
                end else if (ms_elapsed < 10'd360) begin
                    cur_hp = HP_784HZ;
                end else begin
                    cur_hp = HP_1046HZ;
                end
            end
            ID_JAM: begin
                if (ms_elapsed < 10'd60) begin
                    cur_hp = HP_220HZ;
                end else begin
                    cur_hp = HP_160HZ;
                end
            end
            default: begin
                cur_hp = HP_440HZ;
            end
        endcase
    end

    wire ms_tick = (ms_div == (TICK_DIV - 1));

    always @(posedge clk) begin
        if (!rst_n) begin
            active_id <= ID_NONE;
            ms_div <= 17'd0;
            ms_rem <= 10'd0;
            ms_elapsed <= 10'd0;
            tone_cnt <= 20'd0;
            tone_sq <= 1'b0;
            noise_div <= 13'd0;
            noise_lfsr <= 16'hBEEF;
        end else begin
            // prescaled 16-bit lfsr (~20 kHz) so explosion noise stays inside the audio lpf band
            if (noise_div >= (NOISE_DIV - 1)) begin
                noise_div <= 13'd0;
                noise_lfsr <= {noise_lfsr[14:0], noise_lfsr[15] ^ noise_lfsr[13] ^ noise_lfsr[12] ^ noise_lfsr[10]};
            end else begin
                noise_div <= noise_div + 13'd1;
            end

            // priority trigger (bigger game events preempt clicks)
            if (sfx_win) begin
                active_id <= ID_WIN;
                ms_rem <= 10'd560;
                ms_elapsed <= 10'd0;
                ms_div <= 17'd0;
            end else if (sfx_sunk) begin
                active_id <= ID_SUNK;
                ms_rem <= 10'd420;
                ms_elapsed <= 10'd0;
                ms_div <= 17'd0;
            end else if (sfx_skill) begin
                active_id <= ID_SKILL;
                ms_rem <= 10'd340;
                ms_elapsed <= 10'd0;
                ms_div <= 17'd0;
            end else if (sfx_hit) begin
                active_id <= ID_HIT;
                ms_rem <= 10'd200;
                ms_elapsed <= 10'd0;
                ms_div <= 17'd0;
            end else if (sfx_miss) begin
                active_id <= ID_MISS;
                ms_rem <= 10'd150;
                ms_elapsed <= 10'd0;
                ms_div <= 17'd0;
            end else if (sfx_jam) begin
                active_id <= ID_JAM;
                ms_rem <= 10'd140;
                ms_elapsed <= 10'd0;
                ms_div <= 17'd0;
            end else if (sfx_click && (active_id == ID_NONE)) begin
                active_id <= ID_CLICK;
                ms_rem <= 10'd35;
                ms_elapsed <= 10'd0;
                ms_div <= 17'd0;
            end else if (active_id != ID_NONE) begin
                if (ms_tick) begin
                    ms_div <= 17'd0;
                    if (ms_rem <= 10'd1) begin
                        active_id <= ID_NONE;
                        ms_rem <= 10'd0;
                    end else begin
                        ms_rem <= ms_rem - 10'd1;
                        ms_elapsed <= ms_elapsed + 10'd1;
                    end
                end else begin
                    ms_div <= ms_div + 17'd1;
                end
            end

            // square-wave oscillator
            if (active_id == ID_NONE) begin
                tone_cnt <= 20'd0;
                tone_sq <= 1'b0;
            end else if (tone_cnt >= cur_hp) begin
                tone_cnt <= 20'd0;
                tone_sq <= ~tone_sq;
            end else begin
                tone_cnt <= tone_cnt + 20'd1;
            end
        end
    end

    wire raw_wave = use_noise ? (tone_sq ^ noise_lfsr[0]) : tone_sq;
    assign aud_sd = audio_en;
    // open-drain drive (1'bz / 1'b0) for nexys 4 ddr mono audio filter
    assign aud_pwm = (audio_en && (active_id != ID_NONE) && raw_wave) ? 1'bz : 1'b0;

endmodule

`default_nettype wire
