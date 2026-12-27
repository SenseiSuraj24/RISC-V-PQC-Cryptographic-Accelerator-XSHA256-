# Program the Basys 3 over JTAG:  vivado -mode batch -source fpga/basys3/program.tcl [-tclargs <bitfile>]
set script_dir [file dirname [file normalize [info script]]]
set bit [expr {$argc > 0 ? [lindex $argv 0] : "$script_dir/out/top.bit"}]
if {![file exists $bit]} { puts "ERROR: $bit not found (run build.tcl first)"; exit 1 }
open_hw
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7a35t_0] 0]
current_hw_device $dev
set_property PROGRAM.FILE $bit $dev
program_hw_devices $dev
puts "Programmed $bit. The firmware starts running immediately; press the centre button (btnC) to restart it."
close_hw
disconnect_hw_server
