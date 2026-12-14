# script:  build_bitstreams.tcl
# author:  Kuku Dompreh (5707231), Huiheng (5697826)
# purpose: non-project vivado batch build script for all 3 nexys 4 ddr bitstreams (group o)
#
# Usage: vivado -mode batch -nojournal -log build_bitstreams.log -source scripts/build_bitstreams.tcl
#   (or in Vivado GUI: Tools -> Run Tcl Script... -> scripts/build_bitstreams.tcl)
# Outputs (ES2E3 submission naming):
#   bitstreams/GroupO_board3_master.bit  (Board 3: Master)
#   bitstreams/GroupO_board1_player1.bit (Board 1: Slave P1, IS_P2=0)
#   bitstreams/GroupO_board2_player2.bit (Board 2: Slave P2, IS_P2=1)

catch {close_project}

set script_dir [file dirname [file normalize [info script]]]
set root       [file dirname $script_dir]
set part       "xc7a100tcsg324-1"
set out_dir    "$root/bitstreams"

file mkdir $out_dir

proc build_board {name top_mod xdc_file verilog_files generics bit_path} {
    global root part
    puts "========================================================================"
    puts "BUILDING $name (top=$top_mod, generics=$generics)"
    puts "========================================================================"

    create_project -in_memory -part $part
    foreach f $verilog_files {
        read_verilog $f
    }
    read_xdc $xdc_file

    if {[llength $generics] > 0} {
        synth_design -top $top_mod -part $part -include_dirs [list "$root/rtl/game/common"] -generic $generics
    } else {
        synth_design -top $top_mod -part $part -include_dirs [list "$root/rtl/game/common"]
    }

    set latches [get_cells -hier -filter {REF_NAME =~ LD*} -quiet]
    puts "LATCH_COUNT ($name): [llength $latches]"

    opt_design
    place_design
    route_design

    puts "--- UTILIZATION ($name) ---"
    report_utilization -hierarchical -hierarchical_depth 2
    puts "--- TIMING SUMMARY ($name) ---"
    report_timing_summary -delay_type min_max -max_paths 3 -nworst 1
    puts "--- DRC SUMMARY ($name) ---"
    report_drc -ruledecks {default}

    set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
    set whs [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -hold]]
    puts "TIMING_RESULT ($name): WNS=${wns}ns WHS=${whs}ns"

    write_bitstream -force $bit_path
    puts "BITSTREAM_WRITTEN ($name): $bit_path"
    close_project
}

set common_comms [list \
    "$root/rtl/comms/baud_gen.v" \
    "$root/rtl/comms/sync_2ff.v" \
    "$root/rtl/comms/sync_fifo.v" \
    "$root/rtl/comms/uart_tx.v" \
    "$root/rtl/comms/uart_rx.v" \
    "$root/rtl/comms/link_ctrl.v" \
]

set common_io [list \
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
]

set master_rtl [concat $common_comms $common_io [list \
    "$root/rtl/game/common/ship_geom.v" \
    "$root/rtl/game/common/ship_overlap.v" \
    "$root/rtl/game/common/lfsr_prng.v" \
    "$root/rtl/game/master/master_bridge.v" \
    "$root/rtl/game/master/master_state.v" \
    "$root/rtl/game/master/master_fire_eval.v" \
    "$root/rtl/game/master/master_skills.v" \
    "$root/rtl/game/master/master_game_fsm.v" \
    "$root/rtl/game/master/master_core.v" \
    "$root/rtl/top/top_board_master.v" \
]]

set slave_rtl [concat $common_comms $common_io [list \
    "$root/rtl/game/common/ship_geom.v" \
    "$root/rtl/game/common/ship_overlap.v" \
    "$root/rtl/game/slave/slave_bridge.v" \
    "$root/rtl/game/slave/slave_view.v" \
    "$root/rtl/game/slave/slave_game_fsm.v" \
    "$root/rtl/game/slave/slave_core.v" \
    "$root/rtl/top/top_board_slave.v" \
]]

build_board "master"   "top_board_master" "$root/constraints/nexys4ddr_master.xdc"   $master_rtl {}           "$out_dir/GroupO_board3_master.bit"
build_board "slave_p1" "top_board_slave"  "$root/constraints/nexys4ddr_slave_p1.xdc" $slave_rtl  {IS_P2=1'b0} "$out_dir/GroupO_board1_player1.bit"
build_board "slave_p2" "top_board_slave"  "$root/constraints/nexys4ddr_slave_p2.xdc" $slave_rtl  {IS_P2=1'b1} "$out_dir/GroupO_board2_player2.bit"

# Remove legacy Dec 8 bitstream names if present so only the current GroupO_board*.bit files remain
foreach legacy {master.bit slave_p1.bit slave_p2.bit} {
    if {[file exists "$out_dir/$legacy"]} {
        file delete -force "$out_dir/$legacy"
        puts "REMOVED_LEGACY_BITSTREAM: $out_dir/$legacy"
    }
}

puts "ALL_3_BITSTREAMS_BUILT"
# Note: no 'exit' here so Vivado GUI stays open after Tools -> Run Tcl Script...
# (In 'vivado -mode batch', Vivado exits automatically at the end of the script.)
