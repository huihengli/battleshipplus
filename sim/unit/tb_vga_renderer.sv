`timescale 1ns / 1ps

// testbench: tb_vga_renderer
// author:    Huiheng (5697826)
// purpose:   checks vga_renderer in master and slave P1 modes for info bar height, blanking,
//            exact tile colours, sonar overlays, fog-of-war, and optional PPM dump

module tb_vga_renderer;

    `include "game_defs.vh"

    logic clk_pix = 1'b0;
    logic rst_n;

    wire [9:0] pix_x, pix_y;
    wire video_active, frame_tick, hsync_raw, vsync_raw;

    always #20 clk_pix = ~clk_pix; // 25 MHz

    vga_timing u_timing (
        .clk_pix(clk_pix),
        .rst_n(rst_n),
        .pix_x(pix_x),
        .pix_y(pix_y),
        .video_active(video_active),
        .frame_tick(frame_tick),
        .hsync(hsync_raw),
        .vsync(vsync_raw)
    );

    // sample battle scene:
    // P1: BB(1,1,E intact), CR(1,3,S seg0 damaged), PB(4,5,E sunk)
    // P2: BB(8,1,E intact, hidden on slave), CR(11,2,S seg1 damaged, hidden on slave), PB(9,6,E sunk, revealed)
    localparam [11:0] P1_BB = {4'd1, 3'd1, DIR_E, 3'b000};
    localparam [11:0] P1_CR = {4'd1, 3'd3, DIR_S, 3'b001};
    localparam [11:0] P1_PB = {4'd4, 3'd5, DIR_E, 3'b011};
    localparam [11:0] P2_BB = {4'd8, 3'd1, DIR_E, 3'b000};
    localparam [11:0] P2_CR = {4'd11, 3'd2, DIR_S, 3'b010};
    localparam [11:0] P2_PB = {4'd9, 3'd6, DIR_E, 3'b011};

    wire [71:0] ships_flat = {P2_PB, P2_CR, P2_BB, P1_PB, P1_CR, P1_BB};
    wire [5:0] ships_alive = 6'b011_011;
    logic [223:0] shot_marks;
    logic [1:0] tb_screen = SCR_BATTLE;
    logic [1:0] tb_winner = WIN_NONE;
    logic tb_link_ok_p1 = 1'b1;
    logic tb_crt_mode = 1'b0;

    wire m_hs, m_vs, s_hs, s_vs;
    wire [3:0] m_r, m_g, m_b, s_r, s_g, s_b;

    vga_renderer #(.VIEW_MASTER(1'b1), .IS_P2(1'b0)) u_master_vga (
        .clk_pix(clk_pix),
        .rst_n(rst_n),
        .pix_x(pix_x),
        .pix_y(pix_y),
        .video_active(video_active),
        .hsync_in(hsync_raw),
        .vsync_in(vsync_raw),
        .ships_flat(ships_flat),
        .ships_alive(ships_alive),
        .ships_visible(6'b111_111),
        .shot_marks(shot_marks),
        .screen(tb_screen),
        .turn(TURN_P1),
        .winner(tb_winner),
        .round_limit_en(1'b1),
        .rounds_left(4'd12),
        .p1_ready(1'b1),
        .p2_ready(1'b1),
        .freeze_p1(1'b0),
        .freeze_p2(1'b1),
        .p1_hp(3'd4),
        .p2_hp(3'd4),
        .slot0(SKILL_SHOVE),
        .slot1(SKILL_SONAR),
        .charge_move_cnt(1'b1),
        .sonar_ttl(2'd2),
        .sonar_p1_valid(1'b1),
        .sonar_p1_col(4'd8),
        .sonar_p1_row(3'd1),
        .sonar_p1_det(1'b1),
        .sonar_p2_valid(1'b1),
        .sonar_p2_col(4'd4),
        .sonar_p2_row(3'd1),
        .sonar_p2_det(1'b0),
        .sel_ship(SHIP_BB),
        .local_ready(1'b0),
        .aim_col(4'd10),
        .aim_row(3'd3),
        .banner_active(1'b0),
        .banner_skill(LAST_SHOVE),
        .link_ok_p1(tb_link_ok_p1),
        .link_ok_p2(1'b1),
        .crt_mode(tb_crt_mode),
        .easter_egg(1'b0),
        .place_err_flash(1'b0),
        .hit_flash(1'b0),
        .vga_hs(m_hs),
        .vga_vs(m_vs),
        .vga_r(m_r),
        .vga_g(m_g),
        .vga_b(m_b)
    );

    vga_renderer #(.VIEW_MASTER(1'b0), .IS_P2(1'b0)) u_slave_vga (
        .clk_pix(clk_pix),
        .rst_n(rst_n),
        .pix_x(pix_x),
        .pix_y(pix_y),
        .video_active(video_active),
        .hsync_in(hsync_raw),
        .vsync_in(vsync_raw),
        .ships_flat(ships_flat),
        .ships_alive(ships_alive),
        .ships_visible(6'b100_111), // P1 own 3 ships + only sunk P2 PB revealed
        .shot_marks(shot_marks),
        .screen(tb_screen),
        .turn(TURN_P1),
        .winner(tb_winner),
        .round_limit_en(1'b1),
        .rounds_left(4'd12),
        .p1_ready(1'b1),
        .p2_ready(1'b1),
        .freeze_p1(1'b0),
        .freeze_p2(1'b1),
        .p1_hp(3'd4),
        .p2_hp(3'd4),
        .slot0(SKILL_SHOVE),
        .slot1(SKILL_SONAR),
        .charge_move_cnt(1'b1),
        .sonar_ttl(2'd2),
        .sonar_p1_valid(1'b1),
        .sonar_p1_col(4'd8),
        .sonar_p1_row(3'd1),
        .sonar_p1_det(1'b1),
        .sonar_p2_valid(1'b0),
        .sonar_p2_col(4'd4),
        .sonar_p2_row(3'd1),
        .sonar_p2_det(1'b0),
        .sel_ship(SHIP_BB),
        .local_ready(1'b0),
        .aim_col(4'd10),
        .aim_row(3'd3),
        .banner_active(1'b1),
        .banner_skill(LAST_SHOVE),
        .link_ok_p1(tb_link_ok_p1),
        .link_ok_p2(1'b1),
        .crt_mode(tb_crt_mode),
        .easter_egg(1'b0),
        .place_err_flash(1'b0),
        .hit_flash(1'b0),
        .vga_hs(s_hs),
        .vga_vs(s_vs),
        .vga_r(s_r),
        .vga_g(s_g),
        .vga_b(s_b)
    );

    int err_cnt = 0;
    logic [11:0] m_fb [0:479][0:639];
    logic [11:0] s_fb [0:479][0:639];

    function logic [11:0] m_tile_px(input int col, input int row, input int lx, input int ly);
        return m_fb[116 + row * 32 + ly][96 + col * 32 + lx];
    endfunction

    function logic [11:0] s_tile_px(input int col, input int row, input int lx, input int ly);
        return s_fb[116 + row * 32 + ly][96 + col * 32 + lx];
    endfunction

    initial begin
        int fd_m, fd_s, x, y, cyc;
        logic [9:0] prev_x, prev_y;
        logic prev_act;
        bit dump_ppm;

        shot_marks = 224'd0;
        shot_marks[(1 * 14 + 2) * 2 +: 2] = MARK_MISS; // miss under P1 BB seg1 (simulating shoved ship onto old miss)
        shot_marks[(3 * 14 + 1) * 2 +: 2] = MARK_HIT;
        shot_marks[(5 * 14 + 4) * 2 +: 2] = MARK_HIT;
        shot_marks[(5 * 14 + 5) * 2 +: 2] = MARK_HIT;
        shot_marks[(2 * 14 + 5) * 2 +: 2] = MARK_MISS;
        shot_marks[(3 * 14 + 11) * 2 +: 2] = MARK_HIT;
        shot_marks[(6 * 14 + 9) * 2 +: 2] = MARK_HIT;
        shot_marks[(6 * 14 + 10) * 2 +: 2] = MARK_HIT;
        shot_marks[(4 * 14 + 12) * 2 +: 2] = MARK_MISS;

        dump_ppm = $test$plusargs("DUMP_PPM");

        rst_n = 1'b0;
        repeat (5) @(posedge clk_pix);
        rst_n = 1'b1;

        // wait 1 full frame so snapshot captures cleanly during VBLANK, then capture frame 2
        @(posedge frame_tick);
        @(posedge clk_pix);
        #1;
        while (pix_y != 10'd0 || pix_x != 10'd0) begin
            @(posedge clk_pix);
            #1;
        end

        prev_x = 10'd0;
        prev_y = 10'd0;
        prev_act = 1'b0;

        for (cyc = 0; cyc < 800 * 525; cyc++) begin
            prev_x = pix_x;
            prev_y = pix_y;
            prev_act = video_active;
            @(posedge clk_pix);
            #1;

            // check for X/Z across the entire raster
            if (^m_r === 1'bx || ^m_g === 1'bx || ^m_b === 1'bx || m_hs === 1'bx || m_vs === 1'bx ||
                ^s_r === 1'bx || ^s_g === 1'bx || ^s_b === 1'bx || s_hs === 1'bx || s_vs === 1'bx) begin
                $error("X/Z detected on VGA outputs at (%0d,%0d)!", prev_x, prev_y);
                err_cnt++;
            end

            if (prev_act) begin
                m_fb[prev_y][prev_x] = {m_r, m_g, m_b};
                s_fb[prev_y][prev_x] = {s_r, s_g, s_b};
            end else begin
                if ({m_r, m_g, m_b} !== 12'h000 || {s_r, s_g, s_b} !== 12'h000) begin
                    $error("Non-black pixel during blanking at (%0d,%0d): m=%03h s=%03h",
                           prev_x, prev_y, {m_r, m_g, m_b}, {s_r, s_g, s_b});
                    err_cnt++;
                end
            end
        end

        // pixel-level geometry and colour checks
        // info bar bottom border at y=99, x=200 (master purple #95F, slave P1 cyan #3AF)
        if (m_fb[99][200] !== 12'h95F || s_fb[99][200] !== 12'h3AF) begin
            $error("100px Info Bar border mismatch at y=99: m=%03h s=%03h", m_fb[99][200], s_fb[99][200]);
            err_cnt++;
        end

        // info bar bitmap ROM sprites: anchor crest, P1 blue warship, P2 red warship
        if (m_fb[33][369] !== 12'hFB3 || s_fb[33][369] !== 12'hFB3) begin
            $error("Info Bar Anchor sprite mismatch at (369,33): m=%03h s=%03h", m_fb[33][369], s_fb[33][369]);
            err_cnt++;
        end
        if (m_fb[72][152] !== 12'h27D || s_fb[72][152] !== 12'h27D) begin
            $error("Info Bar P1 Warship sprite mismatch at (152,72): m=%03h s=%03h", m_fb[72][152], s_fb[72][152]);
            err_cnt++;
        end
        if (m_fb[72][308] !== 12'hC23 || s_fb[72][308] !== 12'hC23) begin
            $error("Info Bar P2 Warship sprite mismatch at (308,72): m=%03h s=%03h", m_fb[72][308], s_fb[72][308]);
            err_cnt++;
        end

        // G|H centre divider at x=320, y=160 -> bright white #FFF
        if (m_fb[160][320] !== 12'hFFF || s_fb[160][320] !== 12'hFFF) begin
            $error("G|H divider color mismatch: m=%03h s=%03h", m_fb[160][320], s_fb[160][320]);
            err_cnt++;
        end

        // P1 intact BB at (1,1), interior pixel (10,10) -> blue P1 hull #27D on both boards
        if (m_tile_px(1, 1, 10, 10) !== 12'h27D || s_tile_px(1, 1, 10, 10) !== 12'h27D) begin
            $error("P1 intact BB color mismatch: m=%03h s=%03h", m_tile_px(1, 1, 10, 10), s_tile_px(1, 1, 10, 10));
            err_cnt++;
        end

        // P1 damaged CR seg0 at (1,3), pixel (6,10) away from hit cross -> #F52
        if (m_tile_px(1, 3, 6, 10) !== 12'hF52 || s_tile_px(1, 3, 6, 10) !== 12'hF52) begin
            $error("P1 damaged CR color mismatch: m=%03h s=%03h", m_tile_px(1, 3, 6, 10), s_tile_px(1, 3, 6, 10));
            err_cnt++;
        end

        // P1 sunk PB at (4,5), pixel (6,10) -> #811
        if (m_tile_px(4, 5, 6, 10) !== 12'h811 || s_tile_px(4, 5, 6, 10) !== 12'h811) begin
            $error("P1 sunk PB color mismatch: m=%03h s=%03h", m_tile_px(4, 5, 6, 10), s_tile_px(4, 5, 6, 10));
            err_cnt++;
        end

        // fog-of-war: P2 alive BB at (8,1) shows #C23 on master, water (#124/#125) on slave P1
        if (m_tile_px(8, 1, 10, 10) !== 12'hC23) begin
            $error("Master missing P2 alive BB at (8,1): %03h", m_tile_px(8, 1, 10, 10));
            err_cnt++;
        end
        if (s_tile_px(8, 1, 10, 10) !== 12'h124 && s_tile_px(8, 1, 10, 10) !== 12'h125) begin
            $error("FOG-OF-WAR VIOLATION in Slave VGA: P2 alive BB leaked at (8,1): %03h!", s_tile_px(8, 1, 10, 10));
            err_cnt++;
        end

        // P2 revealed sunk PB at (9,6) shows #811 on both master and slave
        if (m_tile_px(9, 6, 6, 10) !== 12'h811 || s_tile_px(9, 6, 6, 10) !== 12'h811) begin
            $error("Revealed sunk P2 PB mismatch: m=%03h s=%03h", m_tile_px(9, 6, 6, 10), s_tile_px(9, 6, 6, 10));
            err_cnt++;
        end

        // miss dot at (12,4) centre -> #8EF; hit cross at (11,3) centre -> #F22
        if (s_tile_px(12, 4, 16, 16) !== 12'h8EF) begin
            $error("Miss marker color mismatch: %03h", s_tile_px(12, 4, 16, 16));
            err_cnt++;
        end
        if (s_tile_px(11, 3, 16, 16) !== 12'hF22) begin
            $error("Hit marker color mismatch: %03h", s_tile_px(11, 3, 16, 16));
            err_cnt++;
        end

        // aiming reticle at (10,3) border (1,1) -> #FF0 on slave, purple #95F (or pulse #FFF) on master
        if (s_tile_px(10, 3, 1, 1) !== 12'hFF0 ||
            (m_tile_px(10, 3, 1, 1) !== 12'h95F && m_tile_px(10, 3, 1, 1) !== 12'hFFF)) begin
            $error("Aim reticle check failed: s=%03h m=%03h", s_tile_px(10, 3, 1, 1), m_tile_px(10, 3, 1, 1));
            err_cnt++;
        end

        // shoved-ship regression: MARK_MISS on P1 BB seg1 (2,1) must NOT draw cyan miss dot over the ship
        if (m_tile_px(2, 1, 16, 16) === 12'h8EF || s_tile_px(2, 1, 16, 16) === 12'h8EF) begin
            $error("Shoved-ship MARK_MISS bleed detected at (2,1): m=%03h s=%03h",
                   m_tile_px(2, 1, 16, 16), s_tile_px(2, 1, 16, 16));
            err_cnt++;
        end

        // verify Info Bar title ("BATTLESHIP PLUS" in COL_AMBER=#FB3) and student IDs ("ID: 5707231 - 5588504 - 5697826" in #FFF)
        begin
            int title_fg, id_fg;
            title_fg = 0;
            id_fg = 0;
            for (y = 8; y < 22; y++) begin
                for (x = 16; x < 256; x++) begin
                    if (m_fb[y][x] == 12'hFB3) title_fg++;
                end
            end
            for (y = 29; y < 36; y++) begin
                for (x = 80; x < 328; x++) begin
                    if (m_fb[y][x] == 12'hFFF) id_fg++;
                end
            end
            if (title_fg < 100 || id_fg < 100) begin
                $error("Info Bar title/IDs missing rendered glyphs: title_fg=%0d id_fg=%0d", title_fg, id_fg);
                err_cnt++;
            end
        end

        // verify Info Bar remains intact (y=99 border visible, CRT doesn't dim y<100) across MENU and VICTORY+LINK-LOST+CRT
        begin
            int mode_i;
            logic [11:0] m_bdr, s_bdr;
            for (mode_i = 0; mode_i < 2; mode_i++) begin
                if (mode_i == 0) begin
                    tb_screen = SCR_MENU;
                    tb_winner = WIN_NONE;
                    tb_link_ok_p1 = 1'b1;
                    tb_crt_mode = 1'b0;
                end else begin
                    tb_screen = SCR_VICTORY;
                    tb_winner = WIN_P3;
                    tb_link_ok_p1 = 1'b0;
                    tb_crt_mode = 1'b1;
                end
                // wait for VBLANK snapshot then sample pixel (200, 99) (odd y=99 also verifies CRT doesn't dim Info Bar)
                @(posedge frame_tick);
                while (pix_y != 10'd99 || pix_x != 10'd200) @(posedge clk_pix);
                @(posedge clk_pix);
                #1;
                m_bdr = {m_r, m_g, m_b};
                s_bdr = {s_r, s_g, s_b};
                if (m_bdr !== 12'h95F || s_bdr !== 12'h3AF) begin
                    $error("Info Bar overwritten/dimmed in mode %0d at (200,99): m=%03h s=%03h", mode_i, m_bdr, s_bdr);
                    err_cnt++;
                end
            end
        end

        // sonar 2x2 border: P1 detected at (8,1) -> #4F4 or #FB0; P2 clear at (4,1) -> #4DF on master only
        if ((s_tile_px(8, 1, 1, 1) !== 12'h4F4) && (s_tile_px(8, 1, 1, 1) !== 12'hFB0)) begin
            $error("P1 Sonar DETECTED border mismatch: %03h", s_tile_px(8, 1, 1, 1));
            err_cnt++;
        end
        if (m_tile_px(4, 1, 1, 1) !== 12'h4DF || s_tile_px(4, 1, 1, 1) === 12'h4DF) begin
            $error("P2 Sonar CLEAR privacy check failed: m=%03h s=%03h", m_tile_px(4, 1, 1, 1), s_tile_px(4, 1, 1, 1));
            err_cnt++;
        end

        if (dump_ppm) begin
            fd_m = $fopen("master_frame.ppm", "w");
            fd_s = $fopen("slave_frame.ppm", "w");
            $fwrite(fd_m, "P3\n640 480\n15\n");
            $fwrite(fd_s, "P3\n640 480\n15\n");
            for (y = 0; y < 480; y++) begin
                for (x = 0; x < 640; x++) begin
                    $fwrite(fd_m, "%0d %0d %0d ", m_fb[y][x][11:8], m_fb[y][x][7:4], m_fb[y][x][3:0]);
                    $fwrite(fd_s, "%0d %0d %0d ", s_fb[y][x][11:8], s_fb[y][x][7:4], s_fb[y][x][3:0]);
                end
                $fwrite(fd_m, "\n");
                $fwrite(fd_s, "\n");
            end
            $fclose(fd_m);
            $fclose(fd_s);
            $display("INFO: Wrote master_frame.ppm and slave_frame.ppm");
        end

        if (err_cnt == 0) begin
            $display("PASS: tb_vga_renderer (Master & Slave 640x480 rendering, blanking, colors & fog-of-war verified with 0 errors)");
        end else begin
            $fatal(1, "FAIL: tb_vga_renderer (%0d errors)", err_cnt);
        end
        $finish;
    end

endmodule
