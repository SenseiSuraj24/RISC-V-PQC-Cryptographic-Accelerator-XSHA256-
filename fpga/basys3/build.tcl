# Vivado batch build for the Basys 3 (XC7A35T-1CPG236C). Tested syntax target: Vivado 2017.x (project-less flow).
#
#   vivado -mode batch -source fpga/basys3/build.tcl -tclargs <firmware.hex> [core_div_x8 ...]
#
# <firmware.hex>   word-per-line hex image produced by scripts/build_fips205_rv32.sh (build/fips205_<tag>/firmware.hex)
# core_div_x8      MMCM divider in eighths; core clock = 1000 MHz / (value / 8).
#                  80 = 100 MHz, 88 = 90.9, 96 = 83.3, 104 = 76.9, 112 = 71.4, 120 = 66.7, 128 = 62.5, 144 = 55.6, 160 = 50 (default list tries all, fastest first)
# The script builds for each divider in turn, writes reports, and stops at the FIRST one that meets
# timing (WNS >= 0). Outputs go to fpga/basys3/out/<MHz>/ : top.bit, utilization, timing, power reports.
set script_dir [file dirname [file normalize [info script]]]
set root       [file normalize "$script_dir/../.."]
if {$argc < 1} { puts "usage: vivado -mode batch -source build.tcl -tclargs <firmware.hex> \[div_x8 ...\]"; exit 1 }
set fw [file normalize [lindex $argv 0]]
if {![file exists $fw]} { puts "ERROR: firmware image $fw not found"; exit 1 }
set dividers [lrange $argv 1 end]
if {[llength $dividers] == 0} { set dividers {80 88 96 104 112 120 128 144 160} }

set part xc7a35tcpg236-1
set rtl_sv [list \
  $root/rtl/sha256/sha256_constants.sv $root/rtl/sha256/sha256_round.sv \
  $root/rtl/sha256/sha256_schedule.sv  $root/rtl/sha256/sha256_core.sv \
  $root/rtl/pcpi/slh_engine.sv $root/rtl/pcpi/xsha256_pcpi.sv $root/rtl/pcpi/zbb_zknh_pcpi.sv \
  $root/rtl/soc/cycle_counter.sv       $root/rtl/soc/soc_ram.sv $root/rtl/soc/uart_tx.sv \
  $root/rtl/soc/riscv_soc.sv           $root/fpga/basys3/fpga_top.sv ]
set rtl_v [list $root/external/picorv32/picorv32.v $root/rtl/cpu/picorv32_wrapper.v]
if {![file exists $root/external/picorv32/picorv32.v]} { puts "ERROR: run 'git submodule update --init' first"; exit 1 }

# Optional: FPGA_DEFS="NO_ZK NO_ENGINE" builds a ladder level for the area table (extra Verilog defines);
#           FPGA_TAG=name puts the results in out/<name>/ so that levels do not overwrite each other.
set extra_defs {}
if {[info exists ::env(FPGA_DEFS)]} { foreach d $::env(FPGA_DEFS) { lappend extra_defs $d } }
set outroot $root/fpga/basys3/out
if {[info exists ::env(FPGA_TAG)]} { set outroot $root/fpga/basys3/out/$::env(FPGA_TAG) }
file mkdir $outroot
set inc $outroot/include
file mkdir $inc
# firmware path as a macro (forward slashes also on Windows)
set fh [open $inc/fw_config.svh w]
puts $fh "`define FW_HEX_PATH \"[string map {\\ /} $fw]\""
close $fh

set defargs [list -verilog_define USE_MMCM]
foreach d $extra_defs { lappend defargs -verilog_define $d }
set summary {}
foreach div $dividers {
  set mhz [format %.1f [expr {1000.0 / ($div / 8.0)}]]
  set odir $outroot/${mhz}MHz
  file mkdir $odir
  puts "=============== core clock $mhz MHz (CORE_DIV_X8=$div) ==============="
  catch {close_design}
  read_verilog -sv $rtl_sv
  read_verilog $rtl_v
  read_xdc $root/fpga/basys3/constraints/basys3.xdc
  # include_dirs: fw_config.svh (generated) first, then the sha256 funcs header
  synth_design -top fpga_top -part $part -flatten_hierarchy rebuilt \
      -include_dirs [list $inc $root/rtl/sha256 $root/fpga/basys3] \
      {*}$defargs -generic CORE_DIV_X8=$div
  write_checkpoint -force $odir/post_synth.dcp
  report_utilization -file $odir/utilization_synth.rpt
  opt_design
  place_design
  phys_opt_design
  route_design
  # Only if routing misses setup timing: one post-route optimisation pass. It re-places and re-routes the worst paths
  # without changing the logic. Builds that already meet timing skip it and stay as they were.
  set wns_routed [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
  if {$wns_routed < 0} {
    puts ">>> $mhz MHz: WNS = $wns_routed ns after routing, running post-route phys_opt_design"
    phys_opt_design -directive AggressiveExplore
  }
  report_route_status -file $odir/route_status.rpt
  write_checkpoint -force $odir/post_route.dcp
  report_utilization    -file $odir/utilization.rpt
  report_utilization -hierarchical -file $odir/utilization_hier.rpt
  report_timing_summary -file $odir/timing_summary.rpt -max_paths 10
  report_timing -file $odir/timing_worst.rpt -max_paths 5 -nworst 1 -sort_by slack
  report_power          -file $odir/power.rpt
  report_clock_utilization -file $odir/clocks.rpt
  set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
  set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
  puts ">>> $mhz MHz: WNS = $wns ns, WHS = $whs ns"
  lappend summary "$mhz MHz  WNS=$wns  WHS=$whs  dir=$odir"
  if {$wns >= 0 && $whs >= 0} {
    write_bitstream -force $odir/top.bit
    file copy -force $odir/top.bit $outroot/top.bit
    set fo [open $outroot/BUILD_RESULT.txt w]
    puts $fo "core_mhz=$mhz\nwns_ns=$wns\nwhs_ns=$whs\nbit=$odir/top.bit"
    close $fo
    puts "Timing met at $mhz MHz -> $outroot/top.bit"
    break
  } else {
    puts "Timing NOT met at $mhz MHz, trying the next (slower) clock."
  }
}
puts "==== summary ===="
foreach l $summary { puts $l }
if {![file exists $outroot/BUILD_RESULT.txt]} { puts "ERROR: no clock in the list met timing"; exit 2 }
