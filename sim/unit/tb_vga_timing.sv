`timescale 1ns / 1ps

// testbench: tb_vga_timing
// purpose: verifies exact 640x480 @ 60 Hz VGA raster geometry on vga_timing:
//          800x525 total raster period, active-LOW HSYNC (96 px) & VSYNC (2 lines),
//          exact active pixel/line counts, and frame_tick cadence.

module tb_vga_timing;

    logic       clk_pix = 1'b0;
    logic       rst_n;
    wire [9:0]  pix_x;
    wire [9:0]  pix_y;
    wire        video_active;
    wire        frame_tick;
    wire        hsync;
    wire        vsync;

    always #20 clk_pix = ~clk_pix; // 25.0 MHz (40 ns period)

    vga_timing dut (
        .clk_pix      (clk_pix),
        .rst_n        (rst_n),
        .pix_x        (pix_x),
        .pix_y        (pix_y),
        .video_active (video_active),
        .frame_tick   (frame_tick),
        .hsync        (hsync),
        .vsync        (vsync)
    );

    int err_cnt = 0;

    initial begin
        int cyc;
        int active_px_in_frame;
        int hs_low_px, hs_fall_cnt, last_hs_fall, hs_period;
        int vs_low_px, vs_fall_cnt, last_vs_fall, vs_period;
        int ft_cnt, last_ft, ft_period;
        logic prev_hs, prev_vs;

        rst_n = 1'b0;
        repeat (5) @(posedge clk_pix);
        rst_n = 1'b1;

        active_px_in_frame = 0;
        hs_low_px = 0; hs_fall_cnt = 0; last_hs_fall = -1;
        vs_low_px = 0; vs_fall_cnt = 0; last_vs_fall = -1;
        ft_cnt    = 0; last_ft     = -1;
        prev_hs   = 1'b1;
        prev_vs   = 1'b1;

        // Run slightly over 2 complete frames (2 * 800 * 525 = 840,000 pixels)
        for (cyc = 0; cyc < 850_000; cyc++) begin
            @(posedge clk_pix);
            #1;

            // Check coordinate bounds & video_active correctness every cycle
            if (pix_x >= 10'd800 || pix_y >= 10'd525) begin
                $error("Coordinate out of bounds: (%0d, %0d)", pix_x, pix_y);
                err_cnt++;
            end
            if (video_active !== ((pix_x < 10'd640) && (pix_y < 10'd480))) begin
                $error("video_active mismatch at (%0d, %0d): %b", pix_x, pix_y, video_active);
                err_cnt++;
            end
            // Exact sync polarity & position checks
            if (hsync !== ~((pix_x >= 10'd656) && (pix_x < 10'd752))) begin
                $error("HSYNC mismatch at x=%0d: %b", pix_x, hsync);
                err_cnt++;
            end
            if (vsync !== ~((pix_y >= 10'd490) && (pix_y < 10'd492))) begin
                $error("VSYNC mismatch at y=%0d: %b", pix_y, vsync);
                err_cnt++;
            end

            // Measure HSYNC pulse width and period
            if (!hsync) hs_low_px++;
            if (prev_hs && !hsync) begin
                hs_fall_cnt++;
                if (last_hs_fall >= 0) begin
                    hs_period = cyc - last_hs_fall;
                    if (hs_period != 800) begin
                        $error("HSYNC period=%0d (expected 800)", hs_period);
                        err_cnt++;
                    end
                end
                last_hs_fall = cyc;
                hs_low_px = 1;
            end
            if (!prev_hs && hsync) begin
                if (hs_low_px != 96) begin
                    $error("HSYNC low width=%0d (expected 96)", hs_low_px);
                    err_cnt++;
                end
            end

            // Measure VSYNC pulse width and period
            if (!vsync) vs_low_px++;
            if (prev_vs && !vsync) begin
                vs_fall_cnt++;
                if (last_vs_fall >= 0) begin
                    vs_period = cyc - last_vs_fall;
                    if (vs_period != 420_000) begin
                        $error("VSYNC period=%0d (expected 420000)", vs_period);
                        err_cnt++;
                    end
                end
                last_vs_fall = cyc;
                vs_low_px = 1;
            end
            if (!prev_vs && vsync) begin
                if (vs_low_px != 1600) begin // 2 lines * 800 pixels
                    $error("VSYNC low width=%0d px (expected 1600 = 2 lines)", vs_low_px);
                    err_cnt++;
                end
            end

            // Measure frame_tick period and active pixel count per frame
            if (video_active) active_px_in_frame++;
            if (frame_tick) begin
                ft_cnt++;
                if (ft_cnt > 1) begin
                    ft_period = cyc - last_ft;
                    if (ft_period != 420_000) begin
                        $error("frame_tick period=%0d (expected 420000)", ft_period);
                        err_cnt++;
                    end
                    if (active_px_in_frame != 640 * 480) begin
                        $error("active pixels per frame=%0d (expected %0d)", active_px_in_frame, 640 * 480);
                        err_cnt++;
                    end
                end
                last_ft = cyc;
                active_px_in_frame = 0;
            end

            prev_hs = hsync;
            prev_vs = vsync;
        end

        if (hs_fall_cnt < 1050 || vs_fall_cnt != 2 || ft_cnt != 2) begin
            $error("Unexpected pulse counts: hs=%0d vs=%0d ft=%0d", hs_fall_cnt, vs_fall_cnt, ft_cnt);
            err_cnt++;
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_vga_timing (800x525 raster, 96-px HSYNC, 2-line VSYNC, 640x480 active verified with 0 errors)");
        end else begin
            $fatal(1, "FAIL: tb_vga_timing (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule
