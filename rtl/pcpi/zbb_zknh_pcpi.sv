// Baseline "S1" scalar-crypto extension, implemented as a PicoRV32 PCPI coprocessor.
// Implements, with the standard RISC-V encodings:
//   Zbb : ror, rori, rev8, andn
//   Zknh: sha256sig0, sha256sig1, sha256sum0, sha256sum1
// Purpose: the fair baseline for the XSHA256 accelerator. A reviewer's first question is
// "what do you gain over the ratified scalar crypto instructions?"; this module lets that be
// measured on the same core, same memory, same simulator (every op takes one PCPI round trip).
module zbb_zknh_pcpi (
    input  logic        clk,
    input  logic        resetn,
    input  logic        pcpi_valid,
    input  logic [31:0] pcpi_insn,
    input  logic [31:0] pcpi_rs1,
    input  logic [31:0] pcpi_rs2,
    output logic        pcpi_wr,
    output logic [31:0] pcpi_rd,
    output logic        pcpi_wait,
    output logic        pcpi_ready
);
    wire [6:0] opc = pcpi_insn[6:0];
    wire [2:0] f3  = pcpi_insn[14:12];
    wire [6:0] f7  = pcpi_insn[31:25];
    wire [11:0] imm = pcpi_insn[31:20];
    wire [4:0] sh_r = pcpi_rs2[4:0];
    wire [4:0] sh_i = pcpi_insn[24:20];

    wire is_op   = (opc == 7'b0110011);
    wire is_opi  = (opc == 7'b0010011);
    wire is_ror  = is_op  && f3 == 3'b101 && f7 == 7'b0110000;
    wire is_andn = is_op  && f3 == 3'b111 && f7 == 7'b0100000;
    wire is_rori = is_opi && f3 == 3'b101 && f7 == 7'b0110000;
    wire is_rev8 = is_opi && f3 == 3'b101 && imm == 12'b011010011000;
    wire is_sum0 = is_opi && f3 == 3'b001 && imm == 12'b000100000000;
    wire is_sum1 = is_opi && f3 == 3'b001 && imm == 12'b000100000001;
    wire is_sig0 = is_opi && f3 == 3'b001 && imm == 12'b000100000010;
    wire is_sig1 = is_opi && f3 == 3'b001 && imm == 12'b000100000011;
    wire match = is_ror | is_andn | is_rori | is_rev8 | is_sum0 | is_sum1 | is_sig0 | is_sig1;

    function automatic [31:0] ror32(input [31:0] x, input [4:0] n);
        ror32 = (x >> n) | (x << ((6'd32 - {1'b0, n}) & 6'd31));
    endfunction
    wire [31:0] a = pcpi_rs1;
    reg  [31:0] res;
    always_comb begin
        res = 32'h0;
        if (is_ror)       res = ror32(a, sh_r);
        else if (is_rori) res = ror32(a, sh_i);
        else if (is_andn) res = a & ~pcpi_rs2;
        else if (is_rev8) res = {a[7:0], a[15:8], a[23:16], a[31:24]};
        else if (is_sum0) res = ror32(a, 2)  ^ ror32(a, 13) ^ ror32(a, 22);
        else if (is_sum1) res = ror32(a, 6)  ^ ror32(a, 11) ^ ror32(a, 25);
        else if (is_sig0) res = ror32(a, 7)  ^ ror32(a, 18) ^ (a >> 3);
        else if (is_sig1) res = ror32(a, 17) ^ ror32(a, 19) ^ (a >> 10);
    end

    always_ff @(posedge clk) begin
        pcpi_wr    <= 1'b0;
        pcpi_ready <= 1'b0;
        pcpi_wait  <= 1'b0;
        pcpi_rd    <= 32'h0;
        if (resetn && pcpi_valid && match && !pcpi_ready) begin
            pcpi_wr    <= 1'b1;
            pcpi_rd    <= res;
            pcpi_ready <= 1'b1;
        end
    end
endmodule
