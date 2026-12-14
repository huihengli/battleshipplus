`timescale 1ns / 1ps
`default_nettype none

// module:  sync_2ff
// author:  Kuku Dompreh (5707231)
// purpose: 2-stage CDC metastability synchroniser for async uart_rx input, resets to idle HIGH

module sync_2ff (
    input wire clk,
    input wire rst_n,
    input wire async_in,
    output wire sync_out
);

    // async_reg tells vivado to keep these two flops close together
    (* ASYNC_REG = "TRUE" *) reg sync_meta;
    (* ASYNC_REG = "TRUE" *) reg sync_stage;

    always @(posedge clk) begin
        if (!rst_n) begin
            sync_meta <= 1'b1;
            sync_stage <= 1'b1;
        end else begin
            sync_meta <= async_in;
            sync_stage <= sync_meta;
        end
    end

    assign sync_out = sync_stage;

endmodule

`default_nettype wire
