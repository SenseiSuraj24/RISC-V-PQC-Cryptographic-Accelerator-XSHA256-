`timescale 1ns / 1ps
// Simulates the Basys 3 top level (reset logic + UART console) and decodes the UART like a PC would.
// Pass criteria: the decoded text contains the line given by +expect=<text> (default "STATUS: ALL PASS"
// or "SELFTEST: PASS"), the LEDs show done+pass, and no trap occurred.
module tb_fpga_top;
    logic clk = 0;
    always #5 clk = ~clk;
    logic btnC = 0;
    wire  RsTx;
    wire [2:0] led;

    // fast UART for simulation: 100 MHz / 2.5 Mbaud = 40 clocks per bit
    fpga_top #(.CORE_DIV_X8(80), .UART_BAUD(2500000)) dut (
        .clk(clk), .btnC(btnC), .RsRx(1'b1), .RsTx(RsTx), .led(led));

    localparam integer BIT = 40;
    string line = "", all = "", expect_s = "PASS";
    longint max_cycles = 200000000, cyc = 0;
    int nchars = 0;

    initial begin
        if (!$value$plusargs("expect=%s", expect_s)) expect_s = "PASS";
        if (!$value$plusargs("maxcycles=%d", max_cycles)) max_cycles = 200000000;
        // UART receiver
        forever begin
            @(negedge RsTx);
            repeat (BIT + BIT/2) @(posedge clk);
            begin
                logic [7:0] b;
                for (int i = 0; i < 8; i++) begin
                    b[i] = RsTx;
                    repeat (BIT) @(posedge clk);
                end
                nchars++;
                all = {all, string'(b)};
                if (b == 8'h0a) begin $display("[UART] %s", line); line = ""; end
                else line = {line, string'(b)};
            end
        end
    end

    int found;
    always @(posedge clk) begin
        cyc <= cyc + 1;
        if (led[2]) begin $display("[TB] FAIL: CPU trap"); $finish(1); end
        if (cyc > max_cycles) begin $display("[TB] TIMEOUT after %0d cycles, %0d chars received", cyc, nchars); $finish(2); end
        if (led[0] && cyc > 1000) begin
            repeat (BIT * 12) @(posedge clk);   // let the last character leave the UART
            found = 0;
            for (int i = 0; i + expect_s.len() <= all.len(); i++)
                if (all.substr(i, i + expect_s.len() - 1) == expect_s) found = 1;
            if (led[1] && found) begin
                $display("[TB] PASS: led=%b, %0d UART chars, found '%s'; core cycles=%0d", led, nchars, expect_s, dut.u_soc.cycle_ctr);
                $finish(0);
            end
            $display("[TB] FAIL: led=%b, expected text '%s' not found", led, expect_s);
            $finish(1);
        end
    end
endmodule
