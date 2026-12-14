# script:  build_loopback.tcl
# author:  Kuku Dompreh (5707231)
# purpose: standalone single-board pmod uart loopback bench vivado build script
#
# Run in Vivado via: Tools -> Run Tcl Script... -> scripts/build_loopback.tcl
# Output: bitstreams/loopback_test.bit

catch {close_project}

set script_dir [file dirname [file normalize [info script]]]
set root       [file dirname $script_dir]
set part       "xc7a100tcsg324-1"
set out_dir    "$root/bitstreams"
file mkdir $out_dir

create_project -in_memory -part $part

foreach f [list \
    "$root/rtl/comms/baud_gen.v" \
    "$root/rtl/comms/sync_2ff.v" \
    "$root/rtl/comms/uart_tx.v" \
    "$root/rtl/comms/uart_rx.v" \
    "$root/rtl/io/btn_debounce.v" \
    "$root/rtl/top/top_loopback_test.v" \
] {
    read_verilog $f
}

read_xdc "$root/constraints/nexys4ddr_loopback.xdc"
synth_design -top top_loopback_test -part $part
opt_design
place_design
route_design
write_bitstream -force "$out_dir/loopback_test.bit"
close_project

puts "========================================================================"
puts "LOOPBACK_READY: $out_dir/loopback_test.bit"
puts "========================================================================"
