`timescale 1ns / 1ps

// Unified SoC RAM written so that synthesis infers Block RAM.
//  - one synchronous port, per-byte write enables, read-first (old data on a write cycle)
//  - registered output: data is valid the cycle after `en`
// 32768 words = 128 KB = 32 RAMB36 on Artix-7 (the XC7A35T has 50).
module soc_ram #(
    parameter WORDS    = 32768,
    parameter INIT_HEX = ""
) (
    input  logic                       clk,
    input  logic                       en,
    input  logic [3:0]                 we,
    input  logic [$clog2(WORDS)-1:0]   addr,
    input  logic [31:0]                wdata,
    output logic [31:0]                rdata
);

    (* ram_style = "block" *) logic [31:0] mem [0:WORDS-1];

    initial begin
        if (INIT_HEX != "") $readmemh(INIT_HEX, mem);
    end

    always_ff @(posedge clk) begin
        if (en) begin
            if (we[0]) mem[addr][ 7: 0] <= wdata[ 7: 0];
            if (we[1]) mem[addr][15: 8] <= wdata[15: 8];
            if (we[2]) mem[addr][23:16] <= wdata[23:16];
            if (we[3]) mem[addr][31:24] <= wdata[31:24];
            rdata <= mem[addr];
        end
    end

endmodule
