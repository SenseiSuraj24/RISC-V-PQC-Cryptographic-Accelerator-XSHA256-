## Digilent Basys 3 (XC7A35T-1CPG236C) constraints for the XSHA256 SoC.
## Pin assignments copied from Digilent's Basys-3-Master.xdc (MIT licence, (c) 2017 Digilent;
## upstream commit c8644a9fe31cc803789643124545d56b3bef4600). Top-level port names below are the
## ones the planned FPGA wrapper (rtl/soc/fpga_top.sv, not written yet) must use.

## 100 MHz clock
set_property -dict { PACKAGE_PIN W5   IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports clk]

## Reset (centre button)
set_property -dict { PACKAGE_PIN U18  IOSTANDARD LVCMOS33 } [get_ports btnC]

## Status LEDs: led[0] = done, led[1] = pass, led[2] = trap
set_property -dict { PACKAGE_PIN U16  IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN E19  IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports {led[2]}]

## USB-UART (FPGA side names as in the Digilent master file: RsRx = FPGA receive, RsTx = FPGA transmit)
set_property -dict { PACKAGE_PIN B18  IOSTANDARD LVCMOS33 } [get_ports RsRx]
set_property -dict { PACKAGE_PIN A18  IOSTANDARD LVCMOS33 } [get_ports RsTx]

## Configuration
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]

## Asynchronous / non-timed I/O
set_false_path -from [get_ports btnC]
set_false_path -from [get_ports RsRx]
set_false_path -to [get_ports RsTx]
set_false_path -to [get_ports {led[*]}]
