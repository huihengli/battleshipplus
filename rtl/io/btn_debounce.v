`timescale 1ns / 1ps
`default_nettype none

// module:  btn_debounce
// author:  Kuku Dompreh (5707231)
// purpose: 5-channel active-high pushbutton synchroniser, 10 ms debouncer,
//          and single-cycle rising-edge pulse generator for nexys 4 ddr buttons

module btn_debounce #(
    parameter integer DEBOUNCE_MAX = 20'd1_000_000 // 10 ms at 100 MHz
)(
    input wire clk,
    input wire rst_n,
    input wire [4:0] btn_raw, // {btn_c, btn_r, btn_l, btn_d, btn_u}
    output reg [4:0] btn_pulse, // 1-cycle active-high rising-edge pulses
    output reg [4:0] btn_level // clean debounced levels
);

    (* ASYNC_REG = "TRUE" *) reg [4:0] sync_m;
    (* ASYNC_REG = "TRUE" *) reg [4:0] sync_s;
    reg [19:0] cnt [0:4];
    integer i;

    always @(posedge clk) begin
        if (!rst_n) begin
            sync_m <= 5'd0;
            sync_s <= 5'd0;
            btn_level <= 5'd0;
            btn_pulse <= 5'd0;
            for (i = 0; i < 5; i = i + 1) begin
                cnt[i] <= 20'd0;
            end
        end else begin
            sync_m <= btn_raw;
            sync_s <= sync_m;
            btn_pulse <= 5'd0;

            for (i = 0; i < 5; i = i + 1) begin
                if (sync_s[i] != btn_level[i]) begin
                    if (cnt[i] >= (DEBOUNCE_MAX - 1)) begin
                        btn_level[i] <= sync_s[i];
                        cnt[i] <= 20'd0;
                        if (sync_s[i]) begin
                            btn_pulse[i] <= 1'b1;
                        end
                    end else begin
                        cnt[i] <= cnt[i] + 20'd1;
                    end
                end else begin
                    cnt[i] <= 20'd0;
                end
            end
        end
    end

endmodule

`default_nettype wire
