`timescale 1ns / 1ps
// =============================================================================
// slh_engine: SLH-DSA-SHA2 (n = 16) hash-block assembler + WOTS+ chain engine  (ladder levels S4 and S5)
//
// FIPS 205 F, PRF, H and T_l (SHA2, security category 1) all hash   PK.seed || 0^48 || ADRSc || M   where the
// first 64 bytes are one block whose result is the chaining value saved in the core's MID register. What is
// left is ONE block:
//        bytes 0..21   ADRSc (compressed address, 22 bytes)
//        bytes 22..    M (16 bytes for F/PRF/chain, 32 bytes for H)
//        then 0x80, zeros, and the 64-bit message length (64 + 22 + |M|) * 8 = 0x330 or 0x3B0.
// S4 builds this block in hardware (no byte copies, no padding code); S5 repeats it s times with the
// output fed back as M and the 32-bit hash address (ADRSc bytes 18..21) incremented: the chain() function.
// Each step costs about 90 cycles (loadmid, 16 word loads, 64 rounds, 4 reads) with no CPU involvement.
//
// The engine drives the existing sha256_core through the same command ports the CPU uses, so the
// verified compression datapath is reused unchanged. It requires MID = the PK.seed chaining value.
// =============================================================================
module slh_engine (
    input  logic        clk,
    input  logic        resetn,

    // register writes (big-endian SHA words)
    input  logic        wr_adrs,          // idx 0: A0,A1   idx 1: A2,A3   idx 2: A4 (a only)
    input  logic [1:0]  adrs_idx,
    input  logic [31:0] adrs_a, adrs_b,
    input  logic        wr_msg,           // M[2*idx], M[2*idx+1], idx 0..3
    input  logic [1:0]  msg_idx,
    input  logic [31:0] msg_a, msg_b,

    // run: hash address j0, number of chained steps (0 = copy), l32 = 32-byte message (H)
    input  logic        start,
    input  logic [31:0] hash0,
    input  logic [31:0] steps,
    input  logic        l32,
    output logic        busy,
    output logic        finished,         // 1-cycle pulse when the run is complete

    // result words (the chain output replaces M[0..3])
    input  logic [1:0]  out_idx,
    output logic [31:0] out_word,

    // drive the SHA-256 core
    output logic        cmd_loadmid,
    output logic        cmd_load,
    output logic [31:0] load_data,
    output logic        cmd_compress,
    input  logic        core_done,
    output logic [2:0]  state_idx,
    input  logic [31:0] state_out
);
    logic [31:0] A [0:4];
    logic [31:0] M [0:7];

    typedef enum logic [2:0] {S_IDLE, S_LM, S_LD, S_CMP, S_WT, S_RD, S_FIN} st_t;
    st_t st;
    logic [4:0]  ldk;
    logic [1:0]  rdk;
    logic [31:0] j, nsteps, h0r;
    logic        l32_q;

    wire [31:0] haddr = h0r + j;

    // ---- block word k (FIPS 180-4 big-endian words) ----
    logic [31:0] bw;
    always_comb begin
        bw = 32'h0;
        case (ldk)
            5'd0: bw = A[0];
            5'd1: bw = A[1];
            5'd2: bw = A[2];
            5'd3: bw = A[3];
            5'd4: bw = {A[4][31:16], haddr[31:16]};
            5'd5: bw = {haddr[15:0], M[0][31:16]};
            5'd6: bw = {M[0][15:0], M[1][31:16]};
            5'd7: bw = {M[1][15:0], M[2][31:16]};
            5'd8: bw = {M[2][15:0], M[3][31:16]};
            5'd9: bw = l32_q ? {M[3][15:0], M[4][31:16]} : {M[3][15:0], 8'h80, 8'h00};
            5'd10: bw = l32_q ? {M[4][15:0], M[5][31:16]} : 32'h0;
            5'd11: bw = l32_q ? {M[5][15:0], M[6][31:16]} : 32'h0;
            5'd12: bw = l32_q ? {M[6][15:0], M[7][31:16]} : 32'h0;
            5'd13: bw = l32_q ? {M[7][15:0], 8'h80, 8'h00} : 32'h0;
            5'd14: bw = 32'h0;
            5'd15: bw = l32_q ? 32'h0000_03B0 : 32'h0000_0330;
            default: bw = 32'h0;
        endcase
    end

    assign busy         = (st != S_IDLE);
    assign finished     = (st == S_FIN);
    assign cmd_loadmid  = (st == S_LM);
    assign cmd_load     = (st == S_LD);
    assign load_data    = bw;
    assign cmd_compress = (st == S_CMP);
    assign state_idx    = {1'b0, rdk};
    assign out_word     = M[out_idx];

    always_ff @(posedge clk) begin
        if (!resetn) begin
            st <= S_IDLE; ldk <= 5'd0; rdk <= 2'd0; j <= 32'd0; nsteps <= 32'd0; h0r <= 32'd0; l32_q <= 1'b0;
            for (int i = 0; i < 5; i++) A[i] <= 32'h0;
            for (int i = 0; i < 8; i++) M[i] <= 32'h0;
        end else begin
            if (wr_adrs && !busy) begin
                case (adrs_idx)
                    2'd0: begin A[0] <= adrs_a; A[1] <= adrs_b; end
                    2'd1: begin A[2] <= adrs_a; A[3] <= adrs_b; end
                    default: A[4] <= adrs_a;
                endcase
            end
            if (wr_msg && !busy) begin
                M[{msg_idx, 1'b0}] <= msg_a;
                M[{msg_idx, 1'b1}] <= msg_b;
            end

            case (st)
                S_IDLE: if (start) begin
                    h0r <= hash0; nsteps <= steps; j <= 32'd0; l32_q <= l32;
                    if (steps == 32'd0) st <= S_FIN; else st <= S_LM;
                end
                S_LM:  begin ldk <= 5'd0; st <= S_LD; end
                S_LD:  begin
                    if (ldk == 5'd15) begin ldk <= 5'd0; st <= S_CMP; end
                    else ldk <= ldk + 5'd1;
                end
                S_CMP: st <= S_WT;
                S_WT:  if (core_done) begin rdk <= 2'd0; st <= S_RD; end
                S_RD:  begin
                    M[{1'b0, rdk}] <= state_out;
                    if (rdk == 2'd3) begin
                        if (j + 32'd1 < nsteps) begin j <= j + 32'd1; st <= S_LM; end
                        else st <= S_FIN;
                    end else rdk <= rdk + 2'd1;
                end
                S_FIN: st <= S_IDLE;
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
