`timescale 1ns / 1ps
`default_nettype none

// module:  sync_fifo
// author:  Kuku Dompreh (5707231), Huiheng (5697826)
// purpose: parameterised single-clock fall-through FIFO with synchronous flush;
//          shared by master_bridge and slave_bridge for TX/RX packet buffering

module sync_fifo #(
    parameter integer DATA_W = 48,
    parameter integer ADDR_W = 4 // depth = 2**ADDR_W
)(
    input wire clk,
    input wire rst_n,
    input wire flush,

    input wire push,
    input wire [DATA_W-1:0] din,
    output wire full,

    input wire pop,
    output wire [DATA_W-1:0] dout,
    output wire empty
);

    localparam integer DEPTH = (1 << ADDR_W);

    reg [DATA_W-1:0] mem [0:DEPTH-1];
    reg [ADDR_W-1:0] wr_ptr;
    reg [ADDR_W-1:0] rd_ptr;
    reg [ADDR_W:0] cnt;

    assign empty = (cnt == {(ADDR_W+1){1'b0}});
    assign full = (cnt == DEPTH[ADDR_W:0]);
    assign dout = mem[rd_ptr];

    wire do_push = !flush && push && !full;
    wire do_pop = !flush && pop && !empty;

    always @(posedge clk) begin
        if (!rst_n || flush) begin
            wr_ptr <= {ADDR_W{1'b0}};
            rd_ptr <= {ADDR_W{1'b0}};
            cnt <= {(ADDR_W+1){1'b0}};
        end else begin
            if (do_push) begin
                mem[wr_ptr] <= din;
                wr_ptr <= wr_ptr + {{(ADDR_W-1){1'b0}}, 1'b1};
            end
            if (do_pop) begin
                rd_ptr <= rd_ptr + {{(ADDR_W-1){1'b0}}, 1'b1};
            end
            case ({do_push, do_pop})
                2'b10: cnt <= cnt + {{ADDR_W{1'b0}}, 1'b1};
                2'b01: cnt <= cnt - {{ADDR_W{1'b0}}, 1'b1};
                default: cnt <= cnt;
            endcase
        end
    end

endmodule

`default_nettype wire
