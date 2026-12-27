// Default for simulation / Yosys ONLY (use -I fpga/basys3/sim). The Vivado flow (build.tcl) generates its own copy
`ifndef FW_HEX_PATH
`define FW_HEX_PATH ""
`endif
