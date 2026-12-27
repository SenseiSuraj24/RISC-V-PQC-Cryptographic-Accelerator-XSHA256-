`timescale 1ns / 1ps

module sha256_schedule (
    input  logic        clk,
    input  logic        resetn,
    input  logic        init,
    input  logic        load_en,
    input  logic [31:0] load_word,
    input  logic        advance_round,
    input  logic [5:0]  round_idx,
    output logic [3:0]  load_count,
    output logic [31:0] w_out
);

    `include "sha256_funcs.vh"

    // Sliding-window message schedule.
    // w_mem[0] always holds the word of the CURRENT round, w_mem[i] holds W[t+i]. After each round the
    // window shifts down by one and w_mem[15] receives the new word W[t+16]. So the round datapath reads a
    // register (no 16:1 read multiplexer in front of the adders) and the new word is computed from
    // fixed taps. Loading writes slot load_ctr exactly as before, so slot i == W[i] before a block starts.
    // Cycle behaviour is identical to the previous indexed-array schedule.
    logic [31:0] w_mem [0:15];
    logic [3:0]  load_ctr;

    assign load_count = load_ctr;

    wire [31:0] w_new = `SIG1(w_mem[14]) + w_mem[9] + `SIG0(w_mem[1]) + w_mem[0];

    assign w_out = w_mem[0];

    integer i;
    always_ff @(posedge clk) begin
        if (!resetn || init) begin
            load_ctr <= 4'd0;
            for (i = 0; i < 16; i = i + 1) begin
                w_mem[i] <= 32'h00000000;
            end
        end else begin
            if (load_en) begin
                w_mem[load_ctr] <= load_word;
                load_ctr <= load_ctr + 4'd1;
            end else if (advance_round) begin
                for (i = 0; i < 15; i = i + 1) begin
                    w_mem[i] <= w_mem[i + 1];
                end
                w_mem[15] <= w_new;
            end
        end
    end

endmodule
