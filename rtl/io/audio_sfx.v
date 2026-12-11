`timescale 1ns / 1ps

// module: audio_sfx
// purpose: PWM mono audio sound-effects synthesizer for Nexys 4 DDR (AUD_PWM / AUD_SD).
//          plays distinct arcade sound effects triggered by 1-cycle event pulses:
//            - sfx_click : short crisp UI/move chirp
//            - sfx_miss  : descending water splash sweep
//            - sfx_hit   : explosive LFSR noise + low bass punch
//            - sfx_sunk  : dramatic 3-note descending alarm
//            - sfx_skill : rising 3-note global skill arpeggio
//            - sfx_win   : 4-note triumphant victory fanfare
//            - sfx_jam   : low 2-pulse blocked/error buzz (placement wall or link wait)

module audio_sfx #(
    parameter integer TICK_DIV = 100_000 // 1 ms tick at 100 MHz
)(
    input  wire clk,
    input  wire rst_n,
    input  wire audio_en,   // SW[0]: 1 = sound enabled, 0 = muted

    input  wire sfx_click,
    input  wire sfx_miss,
    input  wire sfx_hit,
    input  wire sfx_sunk,
    input  wire sfx_skill,
    input  wire sfx_win,
    input  wire sfx_jam,

    output wire aud_pwm,
    output wire aud_sd
);

    localparam [2:0] ID_NONE  = 3'd0;
    localparam [2:0] ID_CLICK = 3'd1;
    localparam [2:0] ID_MISS  = 3'd2;
    localparam [2:0] ID_HIT   = 3'd3;
    localparam [2:0] ID_SUNK  = 3'd4;
    localparam [2:0] ID_SKILL = 3'd5;
    localparam [2:0] ID_WIN   = 3'd6;
    localparam [2:0] ID_JAM   = 3'd7;

    // Half-period counts at 100 MHz (100_000_000 / (2 * freq))
    localparam [19:0] HP_1320HZ = 20'd37_879;
    localparam [19:0] HP_1046HZ = 20'd47_801;
    localparam [19:0] HP_880HZ  = 20'd56_818;
    localparam [19:0] HP_784HZ  = 20'd63_776;
    localparam [19:0] HP_659HZ  = 20'd75_873;
    localparam [19:0] HP_523HZ  = 20'd95_602;
    localparam [19:0] HP_440HZ  = 20'd113_636;
    localparam [19:0] HP_330HZ  = 20'd151_515;
    localparam [19:0] HP_220HZ  = 20'd227_273;
    localparam [19:0] HP_160HZ  = 20'd312_500;

    reg [2:0]  active_id;
    reg [16:0] ms_div;
    reg [9:0]  ms_rem;
    reg [9:0]  ms_elapsed;
    reg [19:0] tone_cnt;
    reg        tone_sq;
    reg [15:0] noise_lfsr;

    // Determine active tone half-period & noise mixing
    reg [19:0] cur_hp;
    reg        use_noise;

    always @(*) begin
        cur_hp    = HP_440HZ;
        use_noise = 1'b0;
        case (active_id)
            ID_CLICK: begin
                cur_hp = HP_880HZ;
            end
            ID_MISS: begin
                if      (ms_elapsed < 10'd45) cur_hp = HP_523HZ;
                else if (ms_elapsed < 10'd95) cur_hp = HP_330HZ;
                else                          cur_hp = HP_220HZ;
            end
            ID_HIT: begin
                cur_hp    = HP_160HZ;
                use_noise = (ms_elapsed < 10'd120);
            end
            ID_SUNK: begin
                if      (ms_elapsed < 10'd120) cur_hp = HP_440HZ;
                else if (ms_elapsed < 10'd240) cur_hp = HP_330HZ;
                else                           cur_hp = HP_220HZ;
                use_noise = (ms_elapsed < 10'd80);
            end
            ID_SKILL: begin
                if      (ms_elapsed < 10'd80)  cur_hp = HP_523HZ;
                else if (ms_elapsed < 10'd160) cur_hp = HP_659HZ;
                else if (ms_elapsed < 10'd240) cur_hp = HP_880HZ;
                else                           cur_hp = HP_1320HZ;
            end
            ID_WIN: begin
                if      (ms_elapsed < 10'd120) cur_hp = HP_523HZ;
                else if (ms_elapsed < 10'd240) cur_hp = HP_659HZ;
                else if (ms_elapsed < 10'd360) cur_hp = HP_784HZ;
                else                           cur_hp = HP_1046HZ;
            end
            ID_JAM: begin
                if      (ms_elapsed < 10'd60) cur_hp = HP_220HZ;
                else                          cur_hp = HP_160HZ;
            end
            default: begin
                cur_hp = HP_440HZ;
            end
        endcase
    end

    wire ms_tick = (ms_div == (TICK_DIV - 1));

    always @(posedge clk) begin
        if (!rst_n) begin
            active_id  <= ID_NONE;
            ms_div     <= 17'd0;
            ms_rem     <= 10'd0;
            ms_elapsed <= 10'd0;
            tone_cnt   <= 20'd0;
            tone_sq    <= 1'b0;
            noise_lfsr <= 16'hBEEF;
        end else begin
            // Free-running 16-bit Galois LFSR for explosion noise
            noise_lfsr <= {noise_lfsr[14:0], noise_lfsr[15] ^ noise_lfsr[13] ^ noise_lfsr[12] ^ noise_lfsr[10]};

            // Priority trigger (higher-drama events preempt click)
            if (sfx_win) begin
                active_id  <= ID_WIN;
                ms_rem     <= 10'd560;
                ms_elapsed <= 10'd0;
                ms_div     <= 17'd0;
            end else if (sfx_sunk) begin
                active_id  <= ID_SUNK;
                ms_rem     <= 10'd420;
                ms_elapsed <= 10'd0;
                ms_div     <= 17'd0;
            end else if (sfx_skill) begin
                active_id  <= ID_SKILL;
                ms_rem     <= 10'd340;
                ms_elapsed <= 10'd0;
                ms_div     <= 17'd0;
            end else if (sfx_hit) begin
                active_id  <= ID_HIT;
                ms_rem     <= 10'd200;
                ms_elapsed <= 10'd0;
                ms_div     <= 17'd0;
            end else if (sfx_miss) begin
                active_id  <= ID_MISS;
                ms_rem     <= 10'd150;
                ms_elapsed <= 10'd0;
                ms_div     <= 17'd0;
            end else if (sfx_jam) begin
                active_id  <= ID_JAM;
                ms_rem     <= 10'd140;
                ms_elapsed <= 10'd0;
                ms_div     <= 17'd0;
            end else if (sfx_click && (active_id == ID_NONE)) begin
                active_id  <= ID_CLICK;
                ms_rem     <= 10'd35;
                ms_elapsed <= 10'd0;
                ms_div     <= 17'd0;
            end else if (active_id != ID_NONE) begin
                if (ms_tick) begin
                    ms_div <= 17'd0;
                    if (ms_rem <= 10'd1) begin
                        active_id <= ID_NONE;
                        ms_rem    <= 10'd0;
                    end else begin
                        ms_rem     <= ms_rem - 10'd1;
                        ms_elapsed <= ms_elapsed + 10'd1;
                    end
                end else begin
                    ms_div <= ms_div + 17'd1;
                end
            end

            // Square-wave oscillator
            if (active_id == ID_NONE) begin
                tone_cnt <= 20'd0;
                tone_sq  <= 1'b0;
            end else if (tone_cnt >= cur_hp) begin
                tone_cnt <= 20'd0;
                tone_sq  <= ~tone_sq;
            end else begin
                tone_cnt <= tone_cnt + 20'd1;
            end
        end
    end

    wire raw_wave = use_noise ? (tone_sq ^ noise_lfsr[0]) : tone_sq;
    assign aud_sd  = audio_en;
    assign aud_pwm = (audio_en && (active_id != ID_NONE)) ? raw_wave : 1'b0;

endmodule
