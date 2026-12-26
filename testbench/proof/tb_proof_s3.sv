// =============================================================================
// PROOF 6: S3 extensions — sha256.savemid / sha256.loadmid / sha256.load2 and the byte-swap flag
//   savemid  custom-0 funct3=101   MID <- H0..H7
//   loadmid  custom-0 funct3=110   H0..H7 <- MID
//   load2    custom-0 funct3=111   load rs1 then rs2 as the next two message words
//   funct7[0]=1 on load/load2/getstate: byte-swap the operand / result
// Claims:
//   [1] Exactness: after init+compress(seed)+savemid, any amount of unrelated hashing, then loadmid,
//       the chaining value equals the saved one bit for bit, and compressing block D from it gives the
//       FIPS 180-4 reference result (checked against an independent golden model on random data).
//   [2] MID is untouched by init/load/compress/getstate and is reusable (many loadmid per savemid);
//       savemid does not disturb H; loadmid does not disturb MID. Reset sets MID to the SHA-256 IV.
//   [3] load2 == two sequential loads (word order rs1 then rs2), 1 PCPI cycle, load counter wraps.
//   [4] funct7[0] byte-swaps load/load2 input and getstate output; funct7=0 behaviour is unchanged.
// =============================================================================
`timescale 1ns / 1ps

module tb_proof_s3;
    logic clk = 0;
    always #5 clk = ~clk;

    logic        resetn;
    logic        pcpi_valid;
    logic [31:0] pcpi_insn, pcpi_rs1, pcpi_rs2, pcpi_rd;
    logic        pcpi_wr, pcpi_wait, pcpi_ready;

    xsha256_pcpi dut (.clk(clk), .resetn(resetn), .pcpi_valid(pcpi_valid), .pcpi_insn(pcpi_insn),
        .pcpi_rs1(pcpi_rs1), .pcpi_rs2(pcpi_rs2), .pcpi_wr(pcpi_wr), .pcpi_rd(pcpi_rd),
        .pcpi_wait(pcpi_wait), .pcpi_ready(pcpi_ready));

    `include "proof_common.svh"

    localparam [2:0] F3_SAVEMID = 3'b101, F3_LOADMID = 3'b110, F3_LOAD2 = 3'b111;

    int errors = 0;
    logic [31:0] rd_val; logic wr_val; int cyc;
    logic [31:0] lcg = 32'h1234abcd;

    function automatic logic [31:0] bsw(input logic [31:0] x);
        return {x[7:0], x[15:8], x[23:16], x[31:24]};
    endfunction
    function automatic logic [31:0] rnd();
        lcg = lcg * 32'd1664525 + 32'd1013904223;
        return lcg ^ (lcg >> 15);
    endfunction

    task automatic do_init();     exec_pcpi(INSN_INIT, 0, 0, rd_val, wr_val, cyc); endtask
    task automatic do_compress(); exec_pcpi(INSN_COMPRESS, 0, 0, rd_val, wr_val, cyc); endtask
    task automatic do_savemid(output int c);
        exec_pcpi(encode_custom0(7'd0, 5'd0, 5'd0, F3_SAVEMID, 5'd0), 0, 0, rd_val, wr_val, c);
        if (wr_val !== 1'b0) begin $display("  [FAIL] savemid wrote rd"); errors++; end
    endtask
    task automatic do_loadmid(output int c);
        exec_pcpi(encode_custom0(7'd0, 5'd0, 5'd0, F3_LOADMID, 5'd0), 0, 0, rd_val, wr_val, c);
        if (wr_val !== 1'b0) begin $display("  [FAIL] loadmid wrote rd"); errors++; end
    endtask
    task automatic do_load2(input logic [31:0] a, input logic [31:0] b, input bit swap, output int c);
        exec_pcpi(encode_custom0({6'd0, swap}, 5'd11, 5'd10, F3_LOAD2, 5'd0), a, b, rd_val, wr_val, c);
        if (wr_val !== 1'b0) begin $display("  [FAIL] load2 wrote rd"); errors++; end
    endtask
    task automatic do_load(input logic [31:0] a, input bit swap);
        exec_pcpi(encode_custom0({6'd0, swap}, 5'd0, 5'd10, XSHA_F3_LOAD, 5'd0), a, 0, rd_val, wr_val, cyc);
    endtask
    task automatic do_get(input int i, input bit swap, output logic [31:0] v);
        exec_pcpi(encode_custom0({6'd0, swap}, 5'd0, 5'd10, XSHA_F3_GETSTATE, 5'd10), i[31:0], 0, rd_val, wr_val, cyc);
        v = rd_val;
        if (cyc !== 1 || wr_val !== 1'b1) begin $display("  [FAIL] getstate handshake cyc=%0d wr=%b", cyc, wr_val); errors++; end
    endtask
    task automatic load_block_l2(input logic [31:0] blk [0:15], input bit swap);
        int c;
        for (int i = 0; i < 16; i += 2) begin
            do_load2(swap ? bsw(blk[i]) : blk[i], swap ? bsw(blk[i+1]) : blk[i+1], swap, c);
            if (c !== 1) begin $display("  [FAIL] load2 took %0d cycles (exp 1)", c); errors++; end
        end
    endtask
    task automatic read_state(input bit swap, output logic [31:0] s [0:7]);
        for (int i = 0; i < 8; i++) do_get(i, swap, s[i]);
    endtask
    task automatic chk8(input string what, input logic [31:0] got [0:7], input logic [31:0] exp [0:7], input bit swap);
        for (int i = 0; i < 8; i++)
            if (got[i] !== (swap ? bsw(exp[i]) : exp[i])) begin
                $display("  [FAIL] %s word %0d: got %08h exp %08h", what, i, got[i], swap ? bsw(exp[i]) : exp[i]);
                errors++;
            end
    endtask

    logic [31:0] S [0:15], D [0:15], D2 [0:15], J [0:15];
    logic [31:0] midref [0:7], exp1 [0:7], exp2 [0:7], got [0:7], ivv [0:7];
    int c1, c2;
    bit sw;

    initial begin
        $display("=================================================================");
        $display("PROOF 6: S3 — sha256.savemid / loadmid / load2 / byte-swap flag");
        $display("=================================================================");
        resetn = 0; pcpi_valid = 0; pcpi_insn = 32'h00000013; pcpi_rs1 = 0; pcpi_rs2 = 0;
        repeat (5) @(posedge clk); #1;
        resetn = 1; repeat (2) @(posedge clk); #1;
        for (int i = 0; i < 8; i++) ivv[i] = NIST_IV[i];

        // --- reset value of MID is the IV (claim 2) ---
        $display("\n[TEST 1] Reset sets MID to the SHA-256 IV:");
        do_init(); do_compress_dummy();
        do_loadmid(c1);
        read_state(0, got); chk8("MID after reset", got, ivv, 0);
        if (c1 !== 1) begin $display("  [FAIL] loadmid took %0d cycles", c1); errors++; end
        $display("  [OK]   loadmid after reset restores the IV (loadmid = %0d PCPI cycle)", c1);

        // --- randomised exactness trials (claims 1, 3, 4) ---
        $display("\n[TEST 2] 40 randomised trials: seed block -> savemid -> pollute -> loadmid -> data blocks:");
        for (int t = 0; t < 40; t++) begin
            sw = t[0];                              // alternate plain / byte-swapped modes
            for (int i = 0; i < 16; i++) begin S[i] = rnd(); D[i] = rnd(); D2[i] = rnd(); J[i] = rnd(); end
            ref_compress_block(ivv, S, midref);
            ref_compress_block(midref, D, exp1);
            ref_compress_block(midref, D2, exp2);

            do_init(); load_block_l2(S, sw); do_compress();
            if (dut.u_core.load_count !== 4'd0) begin $display("  [FAIL] load counter did not wrap"); errors++; end
            read_state(sw, got); chk8("seed result", got, midref, sw);
            do_savemid(c1);
            if (c1 !== 1) begin $display("  [FAIL] savemid took %0d cycles", c1); errors++; end
            read_state(0, got); chk8("H after savemid (must be unchanged)", got, midref, 0);

            // pollute: unrelated hashing from the IV and from H, then init
            do_init(); load_block_l2(J, 0); do_compress(); load_block_l2(J, 0); do_compress(); do_init();

            do_loadmid(c2);
            read_state(0, got); chk8("H after loadmid", got, midref, 0);
            load_block_l2(D, sw); do_compress();
            read_state(sw, got); chk8("D from midstate", got, exp1, sw);

            // MID reusable: loadmid again (after H moved on) and hash a different block
            do_loadmid(c2);
            load_block_l2(D2, sw); do_compress();
            read_state(sw, got); chk8("D2 from midstate (reuse)", got, exp2, sw);

            // mixing: load (single word) with swap flag must equal load2 for the same data
            do_loadmid(c2);
            for (int i = 0; i < 16; i++) do_load(sw ? bsw(D[i]) : D[i], sw);
            do_compress();
            read_state(0, got); chk8("load vs load2 equivalence", got, exp1, 0);
        end
        $display("  [OK]   40/40 trials checked (errors so far: %0d)", errors);

        // --- savemid/loadmid commute with reset ---
        $display("\n[TEST 3] Reset restores MID = IV after MID was overwritten:");
        resetn = 0; repeat (3) @(posedge clk); #1; resetn = 1; repeat (2) @(posedge clk); #1;
        do_init(); load_block_l2(S, 0); do_compress(); do_loadmid(c1);
        read_state(0, got); chk8("MID after second reset", got, ivv, 0);

        $display("\n=================================================================");
        if (errors == 0) $display("PROOF RESULT: sha256.savemid/loadmid/load2 PASSED — S3 instructions verified");
        else             $display("PROOF RESULT: sha256.savemid/loadmid/load2 FAILED with %0d error(s)", errors);
        $display("=================================================================");
        $finish;
    end

    // helper used in TEST 1 only: dirty the chaining value so the test is not vacuous
    task automatic do_compress_dummy();
        int c;
        for (int i = 0; i < 16; i += 2) do_load2(32'hdeadbeef + i, 32'hcafe0000 + i, 0, c);
        do_compress();
    endtask
endmodule
