# script:  build_io_bench.tcl
# author:  Huiheng (5697826)
# purpose: standalone single-board ps/2 + vga i/o bench vivado build script
#
# Run in Vivado via: Tools -> Run Tcl Script... -> scripts/build_io_bench.tcl
# Output: bitstreams/io_bench.bit

catch {close_project}

set script_dir [file dirname [file normalize [info script]]]
set root       [file dirname $script_dir]
set part       "xc7a100tcsg324-1"
set out_dir    "$root/bitstreams"
file mkdir $out_dir

create_project -in_memory -part $part

foreach f [list \
    "$root/rtl/game/common/ship_geom.v" \
    "$root/rtl/io/clk_gen_vga.v" \
    "$root/rtl/io/ps2_rx.v" \
    "$root/rtl/io/ps2_key_decoder.v" \
    "$root/rtl/io/btn_debounce.v" \
    "$root/rtl/io/adxl362_spi.v" \
    "$root/rtl/io/audio_sfx.v" \
    "$root/rtl/io/rgb_status_leds.v" \
    "$root/rtl/io/seven_seg_mux.v" \
    "$root/rtl/io/vga_timing.v" \
    "$root/rtl/io/font_5x7.v" \
    "$root/rtl/io/sprite_rom.v" \
    "$root/rtl/io/vga_info_bar.v" \
    "$root/rtl/io/vga_overlay_text.v" \
    "$root/rtl/io/vga_hud_text.v" \
    "$root/rtl/io/vga_renderer.v" \
    "$root/rtl/top/top_io_bench.v" \
] {
    read_verilog $f
}

read_xdc "$root/constraints/nexys4ddr_io_bench.xdc"
synth_design -top top_io_bench -part $part -include_dirs [list "$root/rtl/game/common"]
opt_design
place_design
route_design
write_bitstream -force "$out_dir/io_bench.bit"
close_project

puts "========================================================================"
puts "IO_BENCH_READY: $out_dir/io_bench.bit"
puts "========================================================================"
