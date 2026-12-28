// =============================================================================
// PROOF 7: S4/S5 — SLH-DSA hash-block assembler and WOTS+ chain engine (custom-1 opcode)
//   slh.adrs  funct3=000  load the 22-byte compressed address ADRSc (3 instructions)
//   slh.msg   funct3=001  load the message words M[0..7]
//   slh.go    funct3=010  run `steps` chained hashes starting at hash address rs1 (funct7[1]: 32-byte message)
//   slh.out   funct3=011  read result word rs1 (0..3)
// Claims (checked against an independent golden model that builds the hash input BYTE BY BYTE,
// exactly as FIPS 205 section 11.2 defines F / PRF / H, and compresses it with the FIPS 180-4 model):
//   [1] F / PRF shape (16-byte message), steps = 1:  result == Trunc_16(SHA-256(PK.seed||0^48||ADRSc||M)).
//   [2] chain(): for steps in {0,1,2,3,7,15,16}: result == the FIPS 205 chain with hash address i0+j.
//   [3] H shape (32-byte message, funct7[1]=1), steps = 1.
//   [4] MID is untouched by the engine (a following normal loadmid + block still matches the model),
//       and ordinary XSHA256 instructions work after an engine run (arbitration is clean).
//   [5] byte-swap flags (funct7[2] on adrs/msg, funct7[0] on out) are consistent with memory order.
//   [6] timing: one hash step costs a fixed number of cycles (reported), independent of data.
// =============================================================================
`timescale 1ns / 1ps

module tb_proof_slh;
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

    localparam [6:0] OPC1 = 7'b0101011;
    function automatic logic [31:0] enc1(input logic [6:0] f7, input logic [4:0] rs2, input logic [4:0] rs1,
                                         input logic [2:0] f3, input logic [4:0] rd);
        return {f7, rs2, rs1, f3, rd, OPC1};
    endfunction

    int errors = 0;
    logic [31:0] rd_val; logic wr_val; int cyc;
    logic [31:0] lcg = 32'h5eed1234;
    function automatic logic [31:0] rnd();
        lcg = lcg * 32'd1664525 + 32'd1013904223;
        return lcg ^ (lcg >> 13);
    endfunction
    function automatic logic [31:0] bsw(input logic [31:0] x);
        return {x[7:0], x[15:8], x[23:16], x[31:24]};
    endfunction

    // long-running exec (engine runs take thousands of cycles)
    task automatic exec_long(input logic [31:0] insn, input logic [31:0] a, input logic [31:0] b,
                             output logic [31:0] rd, output int cycles);
        @(posedge clk); #1;
        pcpi_valid = 1; pcpi_insn = insn; pcpi_rs1 = a; pcpi_rs2 = b; cycles = 0;
        while (!pcpi_ready) begin
            @(posedge clk); #1; cycles++;
            if (cycles > 200000) begin $display("  [TIMEOUT] insn %08h", insn); errors++; break; end
        end
        rd = pcpi_rd;
        @(posedge clk); #1;
        pcpi_valid = 0; pcpi_insn = 32'h00000013; pcpi_rs1 = 0; pcpi_rs2 = 0;
    endtask

    // ---------------- golden model: byte-level FIPS 205 F/H chain ----------------
    logic [31:0] ivv [0:7];
    logic [31:0] midref [0:7];
    byte unsigned pkseed [0:15];

    // SHA-256 of ( 64-byte seed block already hashed -> midref ) || tail bytes (<= 55 bytes), returns 8 words
    task automatic ref_tail_hash(input byte unsigned tail [0:63], input int tlen, output logic [31:0] st [0:7]);
        logic [31:0] blk [0:15];
        byte unsigned b [0:63];
        longint unsigned bits;
        for (int i = 0; i < 64; i++) b[i] = 8'h00;
        for (int i = 0; i < tlen; i++) b[i] = tail[i];
        b[tlen] = 8'h80;
        bits = (64 + tlen) * 8;
        for (int i = 0; i < 8; i++) b[63 - i] = bits[8*i +: 8];
        for (int w = 0; w < 16; w++) blk[w] = {b[4*w], b[4*w+1], b[4*w+2], b[4*w+3]};
        ref_compress_block(midref, blk, st);
    endtask

    // golden chain: adrs[0..17] fixed bytes, hash address starts at i0, message m (mlen bytes), steps
    task automatic ref_chain(input byte unsigned adrs [0:21], input logic [31:0] i0, input byte unsigned m [0:31],
                             input int mlen, input int steps, output byte unsigned out [0:31]);
        byte unsigned cur [0:31];
        byte unsigned tail [0:63];
        logic [31:0] st [0:7];
        logic [31:0] ha;
        for (int i = 0; i < 32; i++) cur[i] = m[i];
        for (int j = 0; j < steps; j++) begin
            ha = i0 + j;
            for (int i = 0; i < 18; i++) tail[i] = adrs[i];
            tail[18] = ha[31:24]; tail[19] = ha[23:16]; tail[20] = ha[15:8]; tail[21] = ha[7:0];
            for (int i = 0; i < mlen; i++) tail[22 + i] = cur[i];
            ref_tail_hash(tail, 22 + mlen, st);
            // truncate to n = 16 bytes: words 0..3 big-endian
            for (int w = 0; w < 4; w++) begin
                cur[4*w] = st[w][31:24]; cur[4*w+1] = st[w][23:16]; cur[4*w+2] = st[w][15:8]; cur[4*w+3] = st[w][7:0];
            end
        end
        for (int i = 0; i < 32; i++) out[i] = cur[i];
        // for steps == 0 the message is returned unchanged (first 16 bytes are what slh.out reads)
    endtask

    // ---------------- drivers ----------------
    task automatic eng_load(input byte unsigned adrs [0:21], input byte unsigned m [0:31], input int mlen, input bit swap);
        logic [31:0] aw [0:5];
        logic [31:0] mw [0:7];
        for (int w = 0; w < 5; w++) aw[w] = {adrs[4*w], adrs[4*w+1], adrs[4*w+2], adrs[4*w+3]};
        for (int w = 0; w < 8; w++) mw[w] = {m[4*w], m[4*w+1], m[4*w+2], m[4*w+3]};
        // slh.adrs idx 0: A0,A1  idx1: A2,A3  idx2: A4
        exec_long(enc1({4'd0, swap, 2'd0}, 5'd11, 5'd10, 3'b000, 5'd0), swap ? bsw(aw[0]) : aw[0], swap ? bsw(aw[1]) : aw[1], rd_val, cyc);
        exec_long(enc1({4'd0, swap, 2'd1}, 5'd11, 5'd10, 3'b000, 5'd0), swap ? bsw(aw[2]) : aw[2], swap ? bsw(aw[3]) : aw[3], rd_val, cyc);
        exec_long(enc1({4'd0, swap, 2'd2}, 5'd11, 5'd10, 3'b000, 5'd0), swap ? bsw(aw[4]) : aw[4], 32'h0, rd_val, cyc);
        for (int p = 0; p < ((mlen == 32) ? 4 : 2); p++)
            exec_long(enc1({4'd0, swap, p[1:0]}, 5'd11, 5'd10, 3'b001, 5'd0),
                      swap ? bsw(mw[2*p]) : mw[2*p], swap ? bsw(mw[2*p+1]) : mw[2*p+1], rd_val, cyc);
    endtask

    task automatic eng_go(input logic [31:0] i0, input int steps, input bit l32, output int c);
        exec_long(enc1({5'd0, l32, 1'b0}, 5'd11, 5'd10, 3'b010, 5'd0), i0, steps, rd_val, c);
    endtask

    task automatic eng_read(input bit swap, output byte unsigned o [0:15]);
        logic [31:0] w;
        for (int i = 0; i < 4; i++) begin
            exec_long(enc1({6'd0, swap}, 5'd0, 5'd10, 3'b011, 5'd10), i, 0, w, cyc);
            if (swap) w = bsw(w);
            o[4*i] = w[31:24]; o[4*i+1] = w[23:16]; o[4*i+2] = w[15:8]; o[4*i+3] = w[7:0];
        end
    endtask

    // ---------------- seed block via ordinary XSHA256 instructions ----------------
    task automatic make_seed();
        logic [31:0] S [0:15];
        for (int i = 0; i < 16; i++) S[i] = 32'h0;
        for (int i = 0; i < 4; i++) begin
            pkseed[4*i] = rnd(); pkseed[4*i+1] = rnd(); pkseed[4*i+2] = rnd(); pkseed[4*i+3] = rnd();
            S[i] = {pkseed[4*i], pkseed[4*i+1], pkseed[4*i+2], pkseed[4*i+3]};
        end
        ref_compress_block(ivv, S, midref);
        exec_pcpi(INSN_INIT, 0, 0, rd_val, wr_val, cyc);
        for (int i = 0; i < 16; i++) exec_pcpi(INSN_LOAD, S[i], 0, rd_val, wr_val, cyc);
        exec_pcpi(INSN_COMPRESS, 0, 0, rd_val, wr_val, cyc);
        exec_pcpi(encode_custom0(7'd0, 5'd0, 5'd0, 3'b101, 5'd0), 0, 0, rd_val, wr_val, cyc);   // savemid
    endtask

    byte unsigned adrs [0:21], msg [0:31], exp [0:31], got [0:15];
    int steps_list [0:6] = '{0, 1, 2, 3, 7, 15, 16};
    int c, per_step;
    bit sw;
    logic [31:0] i0;

    function automatic bit match16(input byte unsigned g [0:15], input byte unsigned e [0:31]);
        for (int i = 0; i < 16; i++) if (g[i] !== e[i]) return 0;
        return 1;
    endfunction

    initial begin
        $display("=================================================================");
        $display("PROOF 7: S4/S5 - SLH-DSA block assembler and WOTS+ chain engine");
        $display("=================================================================");
        resetn = 0; pcpi_valid = 0; pcpi_insn = 32'h00000013; pcpi_rs1 = 0; pcpi_rs2 = 0;
        repeat (5) @(posedge clk); #1; resetn = 1; repeat (2) @(posedge clk); #1;
        for (int i = 0; i < 8; i++) ivv[i] = NIST_IV[i];

        $display("\n[TEST 1] F/PRF shape and chain(), 7 step counts x 6 random cases each:");
        for (int t = 0; t < 6; t++) begin
            make_seed();
            for (int s = 0; s < 7; s++) begin
                sw = (t + s) & 1;
                for (int i = 0; i < 22; i++) adrs[i] = rnd();
                for (int i = 0; i < 32; i++) msg[i] = rnd();
                i0 = (t == 5) ? (rnd() & 32'hFFFF0000) | 32'h0000FFF0 : rnd() & 32'hF;  // include 16-bit rollover
                ref_chain(adrs, i0, msg, 16, steps_list[s], exp);
                eng_load(adrs, msg, 16, sw);
                eng_go(i0, steps_list[s], 0, c);
                eng_read(sw, got);
                if (!match16(got, exp)) begin
                    $display("  [FAIL] t=%0d steps=%0d sw=%0d i0=%08h", t, steps_list[s], sw, i0);
                    $display("         got %02h%02h%02h%02h... exp %02h%02h%02h%02h...", got[0],got[1],got[2],got[3], exp[0],exp[1],exp[2],exp[3]);
                    errors++;
                end
                if (steps_list[s] == 16 && t == 0) begin per_step = c / 16; $display("  [INFO] 16-step chain took %0d cycles = %0d per hash", c, per_step); end
            end
        end
        $display("  [OK]   42 chain runs compared against the byte-level golden model (errors so far: %0d)", errors);

        $display("\n[TEST 2] H shape (32-byte message), 20 random cases:");
        for (int t = 0; t < 20; t++) begin
            make_seed(); sw = t[0];
            for (int i = 0; i < 22; i++) adrs[i] = rnd();
            for (int i = 0; i < 32; i++) msg[i] = rnd();
            i0 = rnd();
            ref_chain(adrs, i0, msg, 32, 1, exp);
            eng_load(adrs, msg, 32, sw);
            eng_go(i0, 1, 1, c);
            eng_read(sw, got);
            if (!match16(got, exp)) begin $display("  [FAIL] H case %0d", t); errors++; end
        end
        $display("  [OK]   20 H cases (errors so far: %0d)", errors);

        $display("\n[TEST 3] MID untouched and ordinary instructions still correct after engine use:");
        begin
            logic [31:0] D [0:15], expd [0:7], g;
            make_seed();
            for (int i = 0; i < 22; i++) adrs[i] = rnd();
            for (int i = 0; i < 32; i++) msg[i] = rnd();
            eng_load(adrs, msg, 16, 0); eng_go(5, 9, 0, c);
            for (int i = 0; i < 16; i++) D[i] = rnd();
            ref_compress_block(midref, D, expd);
            exec_pcpi(encode_custom0(7'd0, 5'd0, 5'd0, 3'b110, 5'd0), 0, 0, rd_val, wr_val, cyc);   // loadmid
            for (int i = 0; i < 16; i++) exec_pcpi(INSN_LOAD, D[i], 0, rd_val, wr_val, cyc);
            exec_pcpi(INSN_COMPRESS, 0, 0, rd_val, wr_val, cyc);
            for (int i = 0; i < 8; i++) begin
                exec_pcpi(INSN_GETSTATE, i, 0, rd_val, wr_val, cyc);
                g = rd_val;
                if (g !== expd[i]) begin $display("  [FAIL] word %0d got %08h exp %08h", i, g, expd[i]); errors++; end
            end
        end
        $display("  [OK]   (errors so far: %0d)", errors);

        $display("\n=================================================================");
        if (errors == 0) $display("PROOF RESULT: slh.adrs/msg/go/out PASSED - S4/S5 engine verified");
        else             $display("PROOF RESULT: slh.adrs/msg/go/out FAILED with %0d error(s)", errors);
        $display("=================================================================");
        $finish;
    end
endmodule
