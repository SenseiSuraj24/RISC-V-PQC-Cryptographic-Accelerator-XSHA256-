`timescale 1ns / 1ps

module riscv_soc #(
    parameter MEM_WORDS = 32768, // 128 KB RAM (0x00000000 - 0x0001ffff)
    parameter FIRMWARE_HEX = "",
    parameter UART_EN      = 0,    // 1: console writes go to a UART (FPGA); 0: $write (simulation, cycle-identical)
    parameter UART_CLKS    = 434,  // core clock cycles per UART bit
    // Accelerator selection, only to measure the area of each ladder level (all default to 1 = the full design).
    //   XSHA_EN=0: no XSHA256 unit (custom-0/custom-1 traps)   ZK_EN=0: no Zbb/Zknh coprocessor
    //   ENGINE_EN=0: XSHA256 unit without the S4/S5 engine (custom-1 not decoded)
    parameter XSHA_EN      = 1,
    parameter ZK_EN        = 1,
    parameter ENGINE_EN    = 1
) (
    input  logic        clk,
    input  logic        resetn,
    output logic        trap,
    output logic        sim_finish,
    output logic        sim_pass,
    output logic [63:0] cycles_out,
    output logic [63:0] insns_out,
    output logic        uart_tx
);

    // CPU Memory Bus
    wire        mem_valid;
    wire        mem_instr;
    logic       mem_ready;
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [ 3:0] mem_wstrb;
    logic [31:0] mem_rdata;

    // Look-Ahead & Trace
    wire        mem_la_read;
    wire        mem_la_write;
    wire [31:0] mem_la_addr;
    wire [31:0] mem_la_wdata;
    wire [ 3:0] mem_la_wstrb;
    wire        trace_valid;
    wire [35:0] trace_data;

    // PCPI Bus
    wire        pcpi_valid;
    wire [31:0] pcpi_insn;
    wire [31:0] pcpi_rs1;
    wire [31:0] pcpi_rs2;
    wire        pcpi_wr;
    wire [31:0] pcpi_rd;
    wire        pcpi_wait;
    wire        pcpi_ready;

    // Instantiate PicoRV32 Core
    picorv32_wrapper #(
        .PROGADDR_RESET (32'h00000000),
        .STACKADDR      (32'h00020000), // Top of 128 KB
        .BARREL_SHIFTER (1),
        .ENABLE_PCPI    (1)
    ) u_cpu (
        .clk         (clk),
        .resetn      (resetn),
        .trap        (trap),

        .mem_valid   (mem_valid),
        .mem_instr   (mem_instr),
        .mem_ready   (mem_ready),
        .mem_addr    (mem_addr),
        .mem_wdata   (mem_wdata),
        .mem_wstrb   (mem_wstrb),
        .mem_rdata   (mem_rdata),

        .mem_la_read (mem_la_read),
        .mem_la_write(mem_la_write),
        .mem_la_addr (mem_la_addr),
        .mem_la_wdata(mem_la_wdata),
        .mem_la_wstrb(mem_la_wstrb),

        .pcpi_valid  (pcpi_valid),
        .pcpi_insn   (pcpi_insn),
        .pcpi_rs1    (pcpi_rs1),
        .pcpi_rs2    (pcpi_rs2),
        .pcpi_wr     (pcpi_wr),
        .pcpi_rd     (pcpi_rd),
        .pcpi_wait   (pcpi_wait),
        .pcpi_ready  (pcpi_ready),

        .irq         (32'h0),
        .eoi         (),

        .trace_valid (trace_valid),
        .trace_data  (trace_data)
    );

    // PCPI coprocessors: XSHA256 accelerator (custom-0) and the S1 Zbb/Zknh baseline.
    // Their opcode spaces are disjoint; results are muxed on whichever one signals ready.
    wire        x_wr, x_wait, x_ready;  wire [31:0] x_rd;
    wire        z_wr, z_wait, z_ready;  wire [31:0] z_rd;
    generate
        if (XSHA_EN) begin : g_xsha
            xsha256_pcpi #(.ENGINE_EN(ENGINE_EN)) u_xsha256 (
                .clk        (clk),
                .resetn     (resetn),
                .pcpi_valid (pcpi_valid),
                .pcpi_insn  (pcpi_insn),
                .pcpi_rs1   (pcpi_rs1),
                .pcpi_rs2   (pcpi_rs2),
                .pcpi_wr    (x_wr),
                .pcpi_rd    (x_rd),
                .pcpi_wait  (x_wait),
                .pcpi_ready (x_ready)
            );
        end else begin : g_no_xsha
            assign x_wr = 1'b0; assign x_rd = 32'h0; assign x_wait = 1'b0; assign x_ready = 1'b0;
        end
        if (ZK_EN) begin : g_zk
            zbb_zknh_pcpi u_zbb_zknh (
                .clk        (clk),
                .resetn     (resetn),
                .pcpi_valid (pcpi_valid),
                .pcpi_insn  (pcpi_insn),
                .pcpi_rs1   (pcpi_rs1),
                .pcpi_rs2   (pcpi_rs2),
                .pcpi_wr    (z_wr),
                .pcpi_rd    (z_rd),
                .pcpi_wait  (z_wait),
                .pcpi_ready (z_ready)
            );
        end else begin : g_no_zk
            assign z_wr = 1'b0; assign z_rd = 32'h0; assign z_wait = 1'b0; assign z_ready = 1'b0;
        end
    endgenerate
    assign pcpi_ready = x_ready | z_ready;
    assign pcpi_wait  = x_wait  | z_wait;
    assign pcpi_wr    = z_ready ? z_wr : x_wr;
    assign pcpi_rd    = z_ready ? z_rd : x_rd;

    // Hardware Cycle and Instruction Counters
    logic [63:0] cycle_ctr;
    logic [63:0] insn_ctr;

    assign cycles_out = cycle_ctr;
    assign insns_out  = insn_ctr;

    cycle_counter u_cycles (
        .clk    (clk),
        .resetn (resetn),
        .cycles (cycle_ctr)
    );

    always_ff @(posedge clk) begin
        if (!resetn) begin
            insn_ctr <= 64'd0;
        end else if (trace_valid) begin
            insn_ctr <= insn_ctr + 64'd1;
        end
    end

    // Unified RAM (128 KB): separate module so synthesis maps it to Block RAM.
    // Synchronous, 1-cycle access; read data is registered inside soc_ram.
    wire [14:0] word_idx = mem_addr[16:2];
    wire is_ram  = (mem_addr < 32'h00020000);
    wire is_mmio = (mem_addr >= 32'h80000000 && mem_addr < 32'h80000100);

    // Console UART (FPGA only). A console write is held off (mem_ready stays low) while the UART is busy.
    wire        uart_busy;
    wire        console_wr = is_mmio && (|mem_wstrb) && (mem_addr[7:0] == 8'h14);
    wire        uart_stall = (UART_EN != 0) && console_wr && uart_busy;
    wire        bus_access = mem_valid && !mem_ready && !uart_stall;
    generate if (UART_EN != 0) begin : g_uart
        uart_tx #(.CLKS_PER_BIT(UART_CLKS)) u_uart (
            .clk(clk), .resetn(resetn),
            .start(bus_access && console_wr), .data(mem_wdata[7:0]),
            .busy(uart_busy), .tx(uart_tx));
    end else begin : g_nouart
        assign uart_busy = 1'b0;
        assign uart_tx   = 1'b1;
    end endgenerate
    wire [31:0] ram_rdata;
    logic [31:0] mmio_rdata;
    logic        sel_ram_q;

    soc_ram #(
        .WORDS    (MEM_WORDS),
        .INIT_HEX (FIRMWARE_HEX)
    ) u_ram (
        .clk   (clk),
        .en    (bus_access && is_ram),
        .we    (mem_wstrb),
        .addr  (word_idx[$clog2(MEM_WORDS)-1:0]),
        .wdata (mem_wdata),
        .rdata (ram_rdata)
    );

    // CPU read data: RAM data (registered in soc_ram) or MMIO/zero data (registered here)
    always_comb mem_rdata = sel_ram_q ? ram_rdata : mmio_rdata;

    always_ff @(posedge clk) begin
        if (!resetn) begin
            mem_ready  <= 1'b0;
            mmio_rdata <= 32'h00000000;
            sel_ram_q  <= 1'b0;
            sim_finish <= 1'b0;
            sim_pass   <= 1'b0;
        end else begin
            mem_ready <= 1'b0;

            if (bus_access) begin
                mem_ready <= 1'b1;
                sel_ram_q <= is_ram;

                if (is_ram) begin
                    // handled by soc_ram
                end else if (is_mmio) begin
                    // MMIO Reads
                    case (mem_addr[7:0])
                        8'h00: mmio_rdata <= cycle_ctr[31:0];
                        8'h04: mmio_rdata <= cycle_ctr[63:32];
                        8'h08: mmio_rdata <= insn_ctr[31:0];
                        8'h0c: mmio_rdata <= insn_ctr[63:32];
                        default: mmio_rdata <= 32'h00000000;
                    endcase

                    // MMIO Writes
                    if (|mem_wstrb) begin
                        if (mem_addr[7:0] == 8'h10) begin
                            // Simulation finish/status control
                            sim_finish <= 1'b1;
                            sim_pass   <= (mem_wdata == 32'h00000001);
                        end else if (mem_addr[7:0] == 8'h14) begin
                            // Console output (UART-like character sink)
`ifndef SYNTHESIS
                            if (UART_EN == 0) $write("%c", mem_wdata[7:0]);
`endif
                        end
                    end
                end else begin
                    mmio_rdata <= 32'h00000000;
                end
            end
        end
    end

endmodule
