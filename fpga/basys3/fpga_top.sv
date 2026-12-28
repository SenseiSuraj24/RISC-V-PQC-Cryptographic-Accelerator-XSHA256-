`timescale 1ns / 1ps
// Basys 3 top level: PicoRV32 + XSHA256 (S3) + Zbb/Zknh baseline SoC, console on the USB-UART.
//
//   clk      100 MHz board clock (W5)
//   btnC     centre button = reset (re-runs the firmware)
//   RsTx     UART to the PC, 115200 8N1 (FPGA transmit, pin A18)
//   led[0]   done (firmware wrote the finish register)
//   led[1]   pass (firmware reported success)
//   led[2]   trap (CPU trapped: illegal instruction / misaligned access)
//
// The core clock comes from an MMCM (VCO 1000 MHz): CORE_MHZ = 1000 / (CORE_DIV_X8 / 8).
//   CORE_DIV_X8 = 80 -> 100 MHz,  96 -> 83.3 MHz,  120 -> 66.7 MHz,  160 -> 50 MHz,  200 -> 40 MHz
// Without -DUSE_MMCM (simulation, Yosys) the board clock is used directly.
// The firmware image is baked into the block RAM through `FW_HEX_PATH, written by build.tcl.
`include "fw_config.svh"

module fpga_top #(
    parameter integer CORE_DIV_X8 = 160,          // 50 MHz default; build.tcl sweeps this
    parameter integer UART_BAUD   = 115200,
    parameter integer CORE_KHZ    = 1000000 / (CORE_DIV_X8 / 8)   // kHz, integer (VCO 1000 MHz)
) (
    input  wire        clk,
    input  wire        btnC,
    input  wire        RsRx,        // unused (keeps the pin constrained)
    output wire        RsTx,
    output wire [2:0]  led
);
    // ---------------- clock ----------------
    wire core_clk, locked;
`ifdef USE_MMCM
    wire clkfb, clkfb_buf, core_clk_unbuf;
    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(10.0),
        .CLKFBOUT_MULT_F(10.0), .DIVCLK_DIVIDE(1),          // VCO = 100 MHz * 10 = 1000 MHz
        .CLKOUT0_DIVIDE_F(CORE_DIV_X8 / 8.0), .CLKOUT0_PHASE(0.0), .CLKOUT0_DUTY_CYCLE(0.5)
    ) u_mmcm (
        .CLKIN1(clk), .CLKFBIN(clkfb_buf), .CLKFBOUT(clkfb),
        .CLKOUT0(core_clk_unbuf), .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0),
        .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(), .CLKFBOUTB()
    );
    BUFG u_fb  (.I(clkfb),          .O(clkfb_buf));
    BUFG u_bufg(.I(core_clk_unbuf), .O(core_clk));
`else
    assign core_clk = clk;
    assign locked   = 1'b1;
`endif

    // ---------------- reset: button synchroniser + power-on stretch ----------------
    logic [2:0] btn_sync = 3'b000;
    logic [7:0] rst_cnt  = 8'd0;
    logic       resetn   = 1'b0;
    always_ff @(posedge core_clk) begin
        btn_sync <= {btn_sync[1:0], btnC};
        if (btn_sync[2] || !locked) begin
            rst_cnt <= 8'd0;
            resetn  <= 1'b0;
        end else if (rst_cnt != 8'hff) begin
            rst_cnt <= rst_cnt + 8'd1;
        end else begin
            resetn <= 1'b1;
        end
    end

    // ---------------- SoC ----------------
    // Ladder-level area builds (see docs/FPGA_RUNBOOK.md): -verilog_define NO_XSHA / NO_ZK / NO_ENGINE
`ifdef NO_XSHA
    localparam XSHA_EN = 0;
`else
    localparam XSHA_EN = 1;
`endif
`ifdef NO_ZK
    localparam ZK_EN = 0;
`else
    localparam ZK_EN = 1;
`endif
`ifdef NO_ENGINE
    localparam ENGINE_EN = 0;
`else
    localparam ENGINE_EN = 1;
`endif
    wire trap, sim_finish, sim_pass;
    wire [63:0] cycles_out, insns_out;
    riscv_soc #(
        .MEM_WORDS    (32768),
        .FIRMWARE_HEX (`FW_HEX_PATH),
        .UART_EN      (1),
        .XSHA_EN      (XSHA_EN), .ZK_EN (ZK_EN), .ENGINE_EN (ENGINE_EN),
        .UART_CLKS    ((CORE_KHZ * 1000 + UART_BAUD / 2) / UART_BAUD)
    ) u_soc (
        .clk(core_clk), .resetn(resetn),
        .trap(trap), .sim_finish(sim_finish), .sim_pass(sim_pass),
        .cycles_out(cycles_out), .insns_out(insns_out), .uart_tx(RsTx)
    );

    assign led = {trap, sim_pass, sim_finish};
    wire unused = &{1'b0, RsRx, insns_out, cycles_out};
endmodule
