`timescale 1ns / 1ps

module tb_riscv_soc;

    logic clk = 0;
    always #5 clk = ~clk;

    logic        resetn;
    logic        trap;
    logic        sim_finish;
    logic        sim_pass;
    logic [63:0] cycles_out;
    logic [63:0] insns_out;

    string firmware_file = "build/firmware.hex";
    longint max_cycles = 20000000; // override with +maxcycles=N for long workloads
    longint cyc_wd;

    // Optional PC-sampling profiler: +pcprof=<file> writes "<pc hex> <cycles>" for every executed
    // word address; scripts/pc_profile.py maps it onto ELF symbols. Costs nothing when not enabled.
    string pcprof_file;
    bit    pcprof_en = 0;
    longint pc_hist [0:32767];
    initial begin
        for (int i = 0; i < 32768; i++) pc_hist[i] = 0;
        if ($value$plusargs("pcprof=%s", pcprof_file)) pcprof_en = 1;
    end
    // Optional sampling window: +pcwin_on=<hex pc> +pcwin_off=<hex pc> count only between the first fetch of
    // the 'on' address and the next fetch of the 'off' address (firmware marks the timed region with two empty
    // functions, see PROFILE_WINDOW in software/fips205_rv32/main.c). Without them every cycle is counted.
    logic [31:0] win_on = 32'hffffffff, win_off = 32'hffffffff;
    bit win_used = 0, win_open = 0;
    initial begin
        if ($value$plusargs("pcwin_on=%h", win_on)) win_used = 1;
        if ($value$plusargs("pcwin_off=%h", win_off)) win_used = 1;
    end
    always @(posedge clk) begin
        if (win_used && resetn) begin
            if (dut.u_cpu.u_picorv32.reg_pc == win_on)  win_open <= 1;
            if (dut.u_cpu.u_picorv32.reg_pc == win_off) win_open <= 0;
        end
    end
    always @(posedge clk) begin
        if (pcprof_en && resetn && (!win_used || win_open)) pc_hist[dut.u_cpu.u_picorv32.reg_pc[16:2]] <= pc_hist[dut.u_cpu.u_picorv32.reg_pc[16:2]] + 1;
    end
    task automatic dump_pcprof();
        int fd;
        if (pcprof_en) begin
            fd = $fopen(pcprof_file, "w");
            for (int i = 0; i < 32768; i++)
                if (pc_hist[i] != 0) $fdisplay(fd, "%08x %0d", i * 4, pc_hist[i]);
            $fclose(fd);
        end
    endtask

    riscv_soc #(
        .MEM_WORDS(32768)
    ) dut (
        .clk        (clk),
        .resetn     (resetn),
        .trap       (trap),
        .sim_finish (sim_finish),
        .sim_pass   (sim_pass),
        .cycles_out (cycles_out),
        .insns_out  (insns_out)
    );

    initial begin
        if ($value$plusargs("firmware=%s", firmware_file)) begin
            $display("[TB] Loading firmware from plusarg: %s", firmware_file);
        end else begin
            $display("[TB] Using default firmware: %s", firmware_file);
        end
        if ($value$plusargs("maxcycles=%d", max_cycles)) begin
            $display("[TB] Cycle limit from plusarg: %0d", max_cycles);
        end
        $readmemh(firmware_file, dut.u_ram.mem);

        resetn = 0;
        repeat (10) @(posedge clk);
        #1;
        resetn = 1;
        $display("[TB] Reset released. SoC executing firmware...");

        // Run until finish, trap, or timeout
        fork
            begin
                wait (sim_finish || trap);
                dump_pcprof();
                repeat (5) @(posedge clk);
                if (trap) begin
                    $display("\n[TB] ERROR: CPU trapped at cycle %0d!", cycles_out);
                    $finish(1);
                end else if (sim_pass) begin
                    $display("\n[TB] SUCCESS: Firmware completed successfully!");
                    $display("[TB] Total CPU Cycles:       %0d", cycles_out);
                    $display("[TB] Total Retired Instructions: %0d", insns_out);
                    if (insns_out > 0)
                        $display("[TB] CPI:                   %0.2f", $itor(cycles_out) / $itor(insns_out));
                    $finish(0);
                end else begin
                    $display("\n[TB] FAILURE: Firmware reported test failure at cycle %0d!", cycles_out);
                    $finish(1);
                end
            end
            begin
                // Timeout after max_cycles clock cycles (default 20,000,000)
                cyc_wd = 0;
                while (cyc_wd < max_cycles) begin @(posedge clk); cyc_wd = cyc_wd + 1; end
                $display("\n[TB] TIMEOUT: Simulation exceeded time limit!");
                $finish(2);
            end
        join
    end

endmodule

