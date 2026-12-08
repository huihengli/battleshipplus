`timescale 1ns / 1ps

// module: clk_gen_vga
// purpose: Artix-7 MMCM clock generator producing phase-aligned 100 MHz system clock
//          and 25 MHz VGA pixel clock from the 100 MHz board oscillator, plus clean
//          synchronized active-low resets for both clock domains.
//          Because clk_100 and clk_25 share the same MMCME2_BASE and matched BUFGs,
//          Vivado STA analyzes 100 MHz <-> 25 MHz transfers as synchronous (0 unsafe CDC).

module clk_gen_vga (
    input  wire clk_in_100m,
    input  wire rst_n,

    output wire clk_100,
    output wire clk_25,
    output wire locked,
    output wire rst_100_n,
    output wire rst_25_n
);

    wire clk_fb_unbuf;
    wire clk_fb_buf;
    wire clk_100_unbuf;
    wire clk_25_unbuf;

    // VCO = 100 MHz * 10.0 / 1 = 1000 MHz (centered in Artix-7 -1 600..1200 MHz range)
    // CLKOUT0 = 1000 / 10.0 = 100.0 MHz
    // CLKOUT1 = 1000 / 40   =  25.0 MHz
    MMCME2_BASE #(
        .BANDWIDTH          ("OPTIMIZED"),
        .CLKFBOUT_MULT_F    (10.0),
        .CLKFBOUT_PHASE     (0.0),
        .CLKIN1_PERIOD      (10.0),
        .CLKOUT0_DIVIDE_F   (10.0),
        .CLKOUT1_DIVIDE     (40),
        .CLKOUT0_DUTY_CYCLE (0.5),
        .CLKOUT1_DUTY_CYCLE (0.5),
        .CLKOUT0_PHASE      (0.0),
        .CLKOUT1_PHASE      (0.0),
        .DIVCLK_DIVIDE      (1),
        .REF_JITTER1        (0.010),
        .STARTUP_WAIT       ("FALSE")
    ) u_mmcm (
        .CLKIN1   (clk_in_100m),
        .CLKFBIN  (clk_fb_buf),
        .RST      (!rst_n),
        .PWRDWN   (1'b0),
        .CLKFBOUT (clk_fb_unbuf),
        .CLKOUT0  (clk_100_unbuf),
        .CLKOUT1  (clk_25_unbuf),
        .LOCKED   (locked),
        .CLKFBOUTB(),
        .CLKOUT0B (),
        .CLKOUT1B (),
        .CLKOUT2  (),
        .CLKOUT2B (),
        .CLKOUT3  (),
        .CLKOUT3B (),
        .CLKOUT4  (),
        .CLKOUT5  (),
        .CLKOUT6  ()
    );

    BUFG u_bufg_fb  (.I(clk_fb_unbuf),  .O(clk_fb_buf));
    BUFG u_bufg_100 (.I(clk_100_unbuf), .O(clk_100));
    BUFG u_bufg_25  (.I(clk_25_unbuf),  .O(clk_25));

    // Asynchronous assert, synchronous deassert reset bridges for both domains
    wire raw_rst_n = rst_n & locked;

    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_100_sync;
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_25_sync;

    always @(posedge clk_100 or negedge raw_rst_n) begin
        if (!raw_rst_n) rst_100_sync <= 2'b00;
        else            rst_100_sync <= {rst_100_sync[0], 1'b1};
    end

    always @(posedge clk_25 or negedge raw_rst_n) begin
        if (!raw_rst_n) rst_25_sync <= 2'b00;
        else            rst_25_sync <= {rst_25_sync[0], 1'b1};
    end

    assign rst_100_n = rst_100_sync[1];
    assign rst_25_n  = rst_25_sync[1];

endmodule
