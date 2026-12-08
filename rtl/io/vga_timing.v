`timescale 1ns / 1ps

// module: vga_timing
// purpose: standard 640x480 @ 60 Hz VGA raster timing generator (25 MHz pixel clock).
//          Horizontal: 640 visible + 16 FP + 96 HS (active-LOW) + 48 BP = 800 pixels
//          Vertical:   480 visible + 10 FP +  2 VS (active-LOW) + 33 BP = 525 lines

module vga_timing (
    input  wire       clk_pix,
    input  wire       rst_n,

    output reg  [9:0] pix_x,        // 0..799 (visible: 0..639)
    output reg  [9:0] pix_y,        // 0..524 (visible: 0..479)
    output wire       video_active, // 1 inside 640x480 visible region
    output wire       frame_tick,   // 1-cycle pulse at start of vertical blanking (0, 480)
    output reg        hsync,        // active-LOW horizontal sync
    output reg        vsync         // active-LOW vertical sync
);

    localparam [9:0] H_VIS   = 10'd640;
    localparam [9:0] H_FP    = 10'd16;
    localparam [9:0] H_SYNC  = 10'd96;
    localparam [9:0] H_TOTAL = 10'd800; // 0..799

    localparam [9:0] V_VIS   = 10'd480;
    localparam [9:0] V_FP    = 10'd10;
    localparam [9:0] V_SYNC  = 10'd2;
    localparam [9:0] V_TOTAL = 10'd525; // 0..524

    localparam [9:0] H_SYNC_START = H_VIS + H_FP;          // 656
    localparam [9:0] H_SYNC_END   = H_VIS + H_FP + H_SYNC; // 752
    localparam [9:0] V_SYNC_START = V_VIS + V_FP;          // 490
    localparam [9:0] V_SYNC_END   = V_VIS + V_FP + V_SYNC; // 492

    wire [9:0] next_x = (pix_x == (H_TOTAL - 10'd1)) ? 10'd0 : (pix_x + 10'd1);
    wire [9:0] next_y = (pix_x == (H_TOTAL - 10'd1))
                        ? ((pix_y == (V_TOTAL - 10'd1)) ? 10'd0 : (pix_y + 10'd1))
                        : pix_y;

    always @(posedge clk_pix) begin
        if (!rst_n) begin
            pix_x <= 10'd0;
            pix_y <= 10'd0;
            hsync <= 1'b1;
            vsync <= 1'b1;
        end else begin
            pix_x <= next_x;
            pix_y <= next_y;
            hsync <= ~((next_x >= H_SYNC_START) && (next_x < H_SYNC_END));
            vsync <= ~((next_y >= V_SYNC_START) && (next_y < V_SYNC_END));
        end
    end

    assign video_active = (pix_x < H_VIS) && (pix_y < V_VIS);
    assign frame_tick   = (pix_x == 10'd0) && (pix_y == V_VIS);

endmodule
