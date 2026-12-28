`timescale 1ns / 1ps

module xsha256_pcpi #(
    parameter ENGINE_EN = 1   // 0: S4/S5 engine not decoded (custom-1 ignored); used to measure per-level area
) (
    input  logic        clk,
    input  logic        resetn,

    // Pico Co-Processor Interface (PCPI)
    input  logic        pcpi_valid,
    input  logic [31:0] pcpi_insn,
    input  logic [31:0] pcpi_rs1,
    input  logic [31:0] pcpi_rs2,
    output logic        pcpi_wr,
    output logic [31:0] pcpi_rd,
    output logic        pcpi_wait,
    output logic        pcpi_ready
);

    localparam [6:0] OPCODE_CUSTOM0 = 7'b0001011;
    localparam [6:0] OPCODE_CUSTOM1 = 7'b0101011;   // S4/S5: SLH-DSA block assembler + chain engine

    wire is_custom0 = pcpi_valid && (pcpi_insn[6:0] == OPCODE_CUSTOM0);
    wire [2:0] funct3 = pcpi_insn[14:12];
    wire [6:0] funct7 = pcpi_insn[31:25];

    wire is_custom1 = (ENGINE_EN != 0) && pcpi_valid && (pcpi_insn[6:0] == OPCODE_CUSTOM1);
    //   custom-1 funct3: 000 slh.adrs (funct7[1:0]=idx; rs1,rs2 = words)  001 slh.msg (funct7[1:0]=idx)
    //                    010 slh.go   (rs1 = first hash address, rs2 = steps, funct7[1] = 32-byte message)
    //                    011 slh.out  (rs1 = word index 0..3, rd = result word; funct7[0] = byte-swap)
    //                    funct7[2] = 1 on slh.adrs / slh.msg: byte-swap both operands
    wire e_adrs = is_custom1 && (funct3 == 3'b000);
    wire e_msg  = is_custom1 && (funct3 == 3'b001);
    wire e_go   = is_custom1 && (funct3 == 3'b010);
    wire e_out  = is_custom1 && (funct3 == 3'b011);

    wire is_init     = is_custom0 && (funct3 == 3'b000);
    wire is_load     = is_custom0 && (funct3 == 3'b001);
    wire is_round    = is_custom0 && (funct3 == 3'b010);
    wire is_getstate = is_custom0 && (funct3 == 3'b011);
    wire is_compress = is_custom0 && (funct3 == 3'b100);

    // ---- S3 extensions (funct3 101/110/111 and funct7[0]); funct7 == 0 keeps the S2 behaviour ----
    //   sha256.savemid  (101): MID <- chaining value H0..H7
    //   sha256.loadmid  (110): chaining value H0..H7 <- MID   (only while idle, between blocks)
    //   sha256.load2    (111): load rs1 then rs2 as the next two message words (2 words per instruction)
    //   funct7[0] = 1 on load / load2: byte-swap the operand(s) (little-endian memory -> SHA big-endian words)
    //   funct7[0] = 1 on getstate: byte-swap the returned word
    wire is_savemid  = is_custom0 && (funct3 == 3'b101);
    wire is_loadmid  = is_custom0 && (funct3 == 3'b110);
    wire is_load2    = is_custom0 && (funct3 == 3'b111);
    wire swap        = funct7[0];

    wire eng_busy;
    // ---- S4/S5 engine; while it runs it owns the core's command ports ----
    logic        e_cmd_loadmid, e_cmd_load, e_cmd_compress;
    logic [31:0] e_load_data;
    logic [2:0]  e_state_idx;
    logic        eng_start, eng_finished;
    logic        eng_wr_adrs, eng_wr_msg;
    logic [1:0]  eng_idx;
    logic [31:0] eng_a, eng_b, eng_out;
    logic [31:0] eng_hash0, eng_steps;
    logic        eng_l32;
    logic        eng_swapw;
    // Core control signals (c_* = from the CPU-facing FSM; the core sees them muxed with the engine's)
    logic        cmd_init;
    logic        cmd_load;
    logic [31:0] load_data;
    logic        cmd_round;
    logic        cmd_compress;
    logic        cmd_savemid;
    logic        cmd_loadmid;
    wire         core_load     = eng_busy ? e_cmd_load     : cmd_load;
    wire         core_compress = eng_busy ? e_cmd_compress : cmd_compress;
    wire         core_loadmid  = eng_busy ? e_cmd_loadmid  : cmd_loadmid;
    wire  [31:0] core_load_data = eng_busy ? e_load_data   : load_data;
    logic [2:0]  state_idx;
    logic [31:0] state_out;
    logic [5:0]  current_round;
    logic        busy;
    logic        done;

    function automatic [31:0] bswap(input [31:0] x);
        bswap = {x[7:0], x[15:8], x[23:16], x[31:24]};
    endfunction

    // load2: the second word is latched at decode and fed one cycle after the first
    logic [31:0] w2_q;
    logic        w2_sel;
    logic        swap_q;
    wire  [31:0] raw_data = w2_sel ? w2_q : pcpi_rs1;
    assign load_data = (w2_sel ? swap_q : swap) ? bswap(raw_data) : raw_data;
    assign state_idx = eng_busy ? e_state_idx : pcpi_rs1[2:0];

    // Instantiate underlying SHA-256 accelerator core
    sha256_core u_core (
        .clk           (clk),
        .resetn        (resetn),
        .cmd_init      (cmd_init),
        .cmd_load      (core_load),
        .load_data     (core_load_data),
        .cmd_round     (cmd_round),
        .cmd_compress  (core_compress),
        .cmd_savemid   (cmd_savemid),
        .cmd_loadmid   (core_loadmid),
        .state_idx     (state_idx),
        .state_out     (state_out),
        .current_round (current_round),
        .busy          (busy),
        .done          (done)
    );

    slh_engine u_eng (
        .clk(clk), .resetn(resetn),
        .wr_adrs(eng_wr_adrs), .adrs_idx(eng_idx), .adrs_a(eng_a), .adrs_b(eng_b),
        .wr_msg(eng_wr_msg),   .msg_idx(eng_idx),  .msg_a(eng_a),  .msg_b(eng_b),
        .start(eng_start), .hash0(eng_hash0), .steps(eng_steps), .l32(eng_l32),
        .busy(eng_busy), .finished(eng_finished),
        .out_idx(pcpi_rs1[1:0]), .out_word(eng_out),
        .cmd_loadmid(e_cmd_loadmid), .cmd_load(e_cmd_load), .load_data(e_load_data),
        .cmd_compress(e_cmd_compress), .core_done(done), .state_idx(e_state_idx), .state_out(state_out)
    );

    // PCPI Handshake FSM states
    localparam [2:0] ST_IDLE     = 3'd0;
    localparam [2:0] ST_COMPRESS = 3'd1;
    localparam [2:0] ST_DONE     = 3'd2;
    localparam [2:0] ST_LOAD2    = 3'd3;
    localparam [2:0] ST_ENG      = 3'd4;

    logic [2:0] state;

    always_ff @(posedge clk) begin
        if (!resetn) begin
            state        <= ST_IDLE;
            pcpi_wr      <= 1'b0;
            pcpi_rd      <= 32'h00000000;
            pcpi_wait    <= 1'b0;
            pcpi_ready   <= 1'b0;
            cmd_init     <= 1'b0;
            cmd_load     <= 1'b0;
            cmd_round    <= 1'b0;
            cmd_compress <= 1'b0;
            cmd_savemid  <= 1'b0;
            cmd_loadmid  <= 1'b0;
            w2_q         <= 32'h0;
            w2_sel       <= 1'b0;
            swap_q       <= 1'b0;
            eng_start    <= 1'b0; eng_wr_adrs <= 1'b0; eng_wr_msg <= 1'b0;
            eng_idx <= 2'd0; eng_a <= 32'h0; eng_b <= 32'h0; eng_hash0 <= 32'h0; eng_steps <= 32'h0; eng_l32 <= 1'b0;
        end else begin
            eng_start <= 1'b0; eng_wr_adrs <= 1'b0; eng_wr_msg <= 1'b0;
            // Default pulse clears
            pcpi_wr      <= 1'b0;
            pcpi_ready   <= 1'b0;
            cmd_init     <= 1'b0;
            cmd_load     <= 1'b0;
            cmd_round    <= 1'b0;
            cmd_compress <= 1'b0;
            cmd_savemid  <= 1'b0;
            cmd_loadmid  <= 1'b0;

            case (state)
                ST_IDLE: begin
                    pcpi_wait <= 1'b0;
                    if (e_adrs || e_msg) begin
                        eng_idx     <= funct7[1:0];
                        eng_a       <= funct7[2] ? bswap(pcpi_rs1) : pcpi_rs1;
                        eng_b       <= funct7[2] ? bswap(pcpi_rs2) : pcpi_rs2;
                        eng_wr_adrs <= e_adrs;
                        eng_wr_msg  <= e_msg;
                        pcpi_ready  <= 1'b1;
                        pcpi_wr     <= 1'b0;
                        state       <= ST_DONE;
                    end else if (e_go) begin
                        eng_hash0 <= pcpi_rs1;
                        eng_steps <= pcpi_rs2;
                        eng_l32   <= funct7[1];
                        eng_start <= 1'b1;
                        pcpi_wait <= 1'b1;
                        state     <= ST_ENG;
                    end else if (e_out) begin
                        pcpi_rd    <= funct7[0] ? bswap(eng_out) : eng_out;
                        pcpi_ready <= 1'b1;
                        pcpi_wr    <= 1'b1;
                        state      <= ST_DONE;
                    end else if (is_custom0) begin
                        if (is_init) begin
                            cmd_init   <= 1'b1;
                            pcpi_ready <= 1'b1;
                            pcpi_wr    <= 1'b0;
                            state      <= ST_DONE;
                        end else if (is_load) begin
                            cmd_load   <= 1'b1;
                            pcpi_ready <= 1'b1;
                            pcpi_wr    <= 1'b0;
                            state      <= ST_DONE;
                        end else if (is_round) begin
                            cmd_round  <= 1'b1;
                            pcpi_ready <= 1'b1;
                            pcpi_wr    <= 1'b0;
                            state      <= ST_DONE;
                        end else if (is_getstate) begin
                            pcpi_rd    <= swap ? bswap(state_out) : state_out;
                            pcpi_ready <= 1'b1;
                            pcpi_wr    <= 1'b1;
                            state      <= ST_DONE;
                        end else if (is_savemid) begin
                            cmd_savemid <= 1'b1;
                            pcpi_ready  <= 1'b1;
                            pcpi_wr     <= 1'b0;
                            state       <= ST_DONE;
                        end else if (is_loadmid) begin
                            cmd_loadmid <= 1'b1;
                            pcpi_ready  <= 1'b1;
                            pcpi_wr     <= 1'b0;
                            state       <= ST_DONE;
                        end else if (is_load2) begin
                            cmd_load   <= 1'b1;       // word 1 (rs1) is loaded next cycle
                            w2_q       <= pcpi_rs2;   // word 2 follows one cycle later from this latch
                            swap_q     <= swap;
                            pcpi_ready <= 1'b1;
                            pcpi_wr    <= 1'b0;
                            state      <= ST_LOAD2;
                        end else if (is_compress) begin
                            cmd_compress <= 1'b1;
                            pcpi_wait    <= 1'b1;
                            state        <= ST_COMPRESS;
                        end
                    end
                end

                ST_COMPRESS: begin
                    pcpi_wait <= 1'b1;
                    if (done) begin
                        pcpi_wait  <= 1'b0;
                        pcpi_ready <= 1'b1;
                        pcpi_wr    <= 1'b0;
                        state      <= ST_DONE;
                    end
                end

                ST_ENG: begin
                    pcpi_wait <= 1'b1;
                    if (eng_finished) begin
                        pcpi_wait  <= 1'b0;
                        pcpi_ready <= 1'b1;
                        pcpi_wr    <= 1'b0;
                        state      <= ST_DONE;
                    end
                end

                ST_LOAD2: begin
                    cmd_load <= 1'b1;   // word 2 (w2_q)
                    w2_sel   <= 1'b1;
                    state    <= ST_DONE;
                end

                ST_DONE: begin
                    w2_sel <= 1'b0;
                    // PicoRV32 deasserts pcpi_valid after sampling pcpi_ready
                    if (!pcpi_valid) begin
                        state <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
