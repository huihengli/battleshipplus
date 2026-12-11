`timescale 1ns / 1ps

// module: adxl362_spi
// purpose: 4-wire SPI Mode-0 (CPOL=0, CPHA=0) master controller for the Nexys 4 DDR
//          on-board Analog Devices ADXL362 3-axis MEMS accelerometer.
//          - Initializes POWER_CTL (reg 0x2D) = 0x02 (Measurement Mode) after reset.
//          - Periodically burst-reads XDATA (0x08), YDATA (0x09), ZDATA (0x0A).
//          - Generates rate-limited directional tilt pulses (tilt_up/dn/lt/rt) and
//            a high-acceleration shake_pulse for gameplay integration (gated by tilt_en).
//          - Exposes live signed 8-bit acl_x / acl_y / acl_z for 7-segment telemetry
//            and hardware PRNG entropy mixing.

module adxl362_spi #(
    parameter integer CLK_HALF_DIV = 50,         // 100 MHz / (2*50) = 1.0 MHz SCLK
    parameter integer POLL_CYCLES  = 1_000_000,  // 10 ms (~100 Hz sample rate)
    parameter integer MOVE_COOLDN  = 25_000_000, // 250 ms (~4 Hz tilt repeat)
    parameter integer SHAKE_COOLDN = 40_000_000  // 400 ms shake lockout
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tilt_en,    // SW[1]: enable tilt/shake gameplay pulses

    // Physical 4-wire SPI interface to ADXL362
    input  wire       acl_miso,
    output reg        acl_mosi,
    output reg        acl_sclk,
    output reg        acl_csn,

    // Live signed 8-bit acceleration axes (~64 LSB = 1g in +/-2g mode)
    output reg  signed [7:0] acl_x,
    output reg  signed [7:0] acl_y,
    output reg  signed [7:0] acl_z,
    output reg               sample_valid,

    // Gameplay-ready 1-cycle control pulses (active only when tilt_en == 1)
    output reg               tilt_up,
    output reg               tilt_dn,
    output reg               tilt_lt,
    output reg               tilt_rt,
    output reg               shake_pulse
);

    // ADXL362 SPI opcodes & registers
    localparam [7:0] CMD_WRITE    = 8'h0A;
    localparam [7:0] CMD_READ     = 8'h0B;
    localparam [7:0] REG_XDATA    = 8'h08;
    localparam [7:0] REG_POWERCTL = 8'h2D;
    localparam [7:0] VAL_MEASURE  = 8'h02;

    // Tilt & shake thresholds (signed 8-bit, ~64 = 1g)
    localparam signed [7:0] TILT_TH  = 8'sd24; // ~0.37g (~22 deg tilt)
    localparam        [8:0] SHAKE_TH = 9'd42;  // abrupt delta-accel spike

    // 2-FF synchronizer on asynchronous MISO input
    (* ASYNC_REG = "TRUE" *) reg miso_m;
    (* ASYNC_REG = "TRUE" *) reg miso_s;

    // SPI engine states
    localparam [2:0] ST_BOOT_WAIT = 3'd0;
    localparam [2:0] ST_CS_LOW    = 3'd1;
    localparam [2:0] ST_SHIFT_LO  = 3'd2;
    localparam [2:0] ST_SHIFT_HI  = 3'd3;
    localparam [2:0] ST_CS_HIGH   = 3'd4;
    localparam [2:0] ST_POLL_WAIT = 3'd5;

    reg [2:0]  st;
    reg        init_done;   // 0 = send POWER_CTL write (3 bytes), 1 = burst read X/Y/Z (5 bytes)
    reg [2:0]  byte_idx;
    reg [2:0]  bit_idx;
    reg [7:0]  tx_shift;
    reg [7:0]  rx_shift;
    reg [7:0]  div_cnt;
    reg [23:0] wait_cnt;

    reg signed [7:0] rx_x_buf, rx_y_buf, rx_z_buf;
    reg signed [7:0] prev_x, prev_y, prev_z;
    reg              prev_valid;

    reg [25:0] move_cd;
    reg [25:0] shake_cd;

    // Next TX byte mux for current SPI transaction
    function [7:0] next_tx_byte;
        input       is_read;
        input [2:0] bidx;
        begin
            if (!is_read) begin
                case (bidx)
                    3'd0:    next_tx_byte = CMD_WRITE;
                    3'd1:    next_tx_byte = REG_POWERCTL;
                    3'd2:    next_tx_byte = VAL_MEASURE;
                    default: next_tx_byte = 8'h00;
                endcase
            end else begin
                case (bidx)
                    3'd0:    next_tx_byte = CMD_READ;
                    3'd1:    next_tx_byte = REG_XDATA;
                    default: next_tx_byte = 8'h00;
                endcase
            end
        end
    endfunction

    wire [2:0] last_byte = init_done ? 3'd4 : 3'd2;

    // Combinational absolute deltas for shake detection
    wire signed [8:0] dx_s = {acl_x[7], acl_x} - {prev_x[7], prev_x};
    wire signed [8:0] dy_s = {acl_y[7], acl_y} - {prev_y[7], prev_y};
    wire signed [8:0] dz_s = {acl_z[7], acl_z} - {prev_z[7], prev_z};
    wire [8:0] dx_abs = dx_s[8] ? (~dx_s + 9'd1) : dx_s;
    wire [8:0] dy_abs = dy_s[8] ? (~dy_s + 9'd1) : dy_s;
    wire [8:0] dz_abs = dz_s[8] ? (~dz_s + 9'd1) : dz_s;
    wire [9:0] delta_sum = {1'b0, dx_abs} + {1'b0, dy_abs} + {1'b0, dz_abs};

    always @(posedge clk) begin
        if (!rst_n) begin
            miso_m       <= 1'b0;
            miso_s       <= 1'b0;
            st           <= ST_BOOT_WAIT;
            init_done    <= 1'b0;
            byte_idx     <= 3'd0;
            bit_idx      <= 3'd0;
            tx_shift     <= 8'd0;
            rx_shift     <= 8'd0;
            div_cnt      <= 8'd0;
            wait_cnt     <= 24'd0;
            acl_csn      <= 1'b1;
            acl_sclk     <= 1'b0;
            acl_mosi     <= 1'b0;
            rx_x_buf     <= 8'sd0;
            rx_y_buf     <= 8'sd0;
            rx_z_buf     <= 8'sd0;
            acl_x        <= 8'sd0;
            acl_y        <= 8'sd0;
            acl_z        <= 8'sd0;
            prev_x       <= 8'sd0;
            prev_y       <= 8'sd0;
            prev_z       <= 8'sd0;
            prev_valid   <= 1'b0;
            sample_valid <= 1'b0;
            move_cd      <= 26'd0;
            shake_cd     <= 26'd0;
            tilt_up      <= 1'b0;
            tilt_dn      <= 1'b0;
            tilt_lt      <= 1'b0;
            tilt_rt      <= 1'b0;
            shake_pulse  <= 1'b0;
        end else begin
            miso_m       <= acl_miso;
            miso_s       <= miso_m;
            sample_valid <= 1'b0;
            tilt_up      <= 1'b0;
            tilt_dn      <= 1'b0;
            tilt_lt      <= 1'b0;
            tilt_rt      <= 1'b0;
            shake_pulse  <= 1'b0;

            if (move_cd  > 26'd0) move_cd  <= move_cd  - 26'd1;
            if (shake_cd > 26'd0) shake_cd <= shake_cd - 26'd1;

            // -----------------------------------------------------------------
            // SPI Mode-0 State Machine
            // -----------------------------------------------------------------
            case (st)
                ST_BOOT_WAIT: begin
                    acl_csn  <= 1'b1;
                    acl_sclk <= 1'b0;
                    if (wait_cnt >= (POLL_CYCLES - 1)) begin
                        wait_cnt <= 24'd0;
                        byte_idx <= 3'd0;
                        bit_idx  <= 3'd7;
                        tx_shift <= next_tx_byte(init_done, 3'd0);
                        acl_csn  <= 1'b0;
                        acl_mosi <= next_tx_byte(init_done, 3'd0) >> 7;
                        div_cnt  <= 8'd0;
                        st       <= ST_CS_LOW;
                    end else begin
                        wait_cnt <= wait_cnt + 24'd1;
                    end
                end

                ST_CS_LOW: begin
                    // CS setup time before first rising SCLK edge
                    if (div_cnt >= (CLK_HALF_DIV - 1)) begin
                        div_cnt  <= 8'd0;
                        acl_sclk <= 1'b1;
                        rx_shift <= {rx_shift[6:0], miso_s};
                        st       <= ST_SHIFT_HI;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_SHIFT_HI: begin
                    // SCLK HIGH phase; drop SCLK and advance bit/byte
                    if (div_cnt >= (CLK_HALF_DIV - 1)) begin
                        div_cnt  <= 8'd0;
                        acl_sclk <= 1'b0;

                        if (bit_idx == 3'd0) begin
                            // Capture received data bytes during burst read
                            if (init_done) begin
                                if (byte_idx == 3'd2) rx_x_buf <= rx_shift;
                                if (byte_idx == 3'd3) rx_y_buf <= rx_shift;
                                if (byte_idx == 3'd4) rx_z_buf <= rx_shift;
                            end

                            if (byte_idx == last_byte) begin
                                st <= ST_CS_HIGH;
                            end else begin
                                byte_idx <= byte_idx + 3'd1;
                                bit_idx  <= 3'd7;
                                tx_shift <= next_tx_byte(init_done, byte_idx + 3'd1);
                                acl_mosi <= next_tx_byte(init_done, byte_idx + 3'd1) >> 7;
                                st       <= ST_SHIFT_LO;
                            end
                        end else begin
                            bit_idx  <= bit_idx - 3'd1;
                            tx_shift <= {tx_shift[6:0], 1'b0};
                            acl_mosi <= tx_shift[6];
                            st       <= ST_SHIFT_LO;
                        end
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_SHIFT_LO: begin
                    // SCLK LOW phase; raise SCLK and sample MISO
                    if (div_cnt >= (CLK_HALF_DIV - 1)) begin
                        div_cnt  <= 8'd0;
                        acl_sclk <= 1'b1;
                        rx_shift <= {rx_shift[6:0], miso_s};
                        st       <= ST_SHIFT_HI;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_CS_HIGH: begin
                    // Hold CS low for half SCLK before deasserting
                    if (div_cnt >= (CLK_HALF_DIV - 1)) begin
                        div_cnt  <= 8'd0;
                        acl_csn  <= 1'b1;
                        acl_mosi <= 1'b0;
                        wait_cnt <= 24'd0;

                        if (!init_done) begin
                            init_done <= 1'b1;
                        end else begin
                            prev_x       <= acl_x;
                            prev_y       <= acl_y;
                            prev_z       <= acl_z;
                            acl_x        <= rx_x_buf;
                            acl_y        <= rx_y_buf;
                            acl_z        <= rx_z_buf;
                            sample_valid <= 1'b1;
                        end
                        st <= ST_POLL_WAIT;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_POLL_WAIT: begin
                    acl_csn  <= 1'b1;
                    acl_sclk <= 1'b0;
                    if (wait_cnt >= (POLL_CYCLES - 1)) begin
                        wait_cnt <= 24'd0;
                        byte_idx <= 3'd0;
                        bit_idx  <= 3'd7;
                        tx_shift <= next_tx_byte(init_done, 3'd0);
                        acl_csn  <= 1'b0;
                        acl_mosi <= next_tx_byte(init_done, 3'd0) >> 7;
                        div_cnt  <= 8'd0;
                        st       <= ST_CS_LOW;
                    end else begin
                        wait_cnt <= wait_cnt + 24'd1;
                    end
                end

                default: st <= ST_BOOT_WAIT;
            endcase

            // -----------------------------------------------------------------
            // Tilt & Shake Event Classifier (fires 1 cycle after sample_valid)
            // -----------------------------------------------------------------
            if (sample_valid) begin
                prev_valid <= 1'b1;
                if (tilt_en) begin
                    // Shake has priority over tilt
                    if (prev_valid && (shake_cd == 26'd0) && (delta_sum >= {1'b0, SHAKE_TH})) begin
                        shake_pulse <= 1'b1;
                        shake_cd    <= SHAKE_COOLDN - 1;
                        move_cd     <= MOVE_COOLDN  - 1;
                    end else if (move_cd == 26'd0) begin
                        // Choose dominant axis above deadzone
                        if (acl_x > TILT_TH) begin
                            tilt_rt <= 1'b1;
                            move_cd <= MOVE_COOLDN - 1;
                        end else if (acl_x < -TILT_TH) begin
                            tilt_lt <= 1'b1;
                            move_cd <= MOVE_COOLDN - 1;
                        end else if (acl_y > TILT_TH) begin
                            tilt_dn <= 1'b1;
                            move_cd <= MOVE_COOLDN - 1;
                        end else if (acl_y < -TILT_TH) begin
                            tilt_up <= 1'b1;
                            move_cd <= MOVE_COOLDN - 1;
                        end
                    end
                end
            end
        end
    end

endmodule
