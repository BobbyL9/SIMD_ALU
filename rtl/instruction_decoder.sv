// =============================================================================
// instruction_decoder.sv — Decodes a 32-bit SIMD instruction
// =============================================================================
// Pure combinational — extracts opcode, register addresses, and immediate
// from the instruction word.
//
// Instruction format:
//   [31:27] opcode
//   [26:22] vdst   (destination register)
//   [21:17] vsrc1  (source 1 register)
//   [16:12] vsrc0  (source 0 register)
//   [11:0]  immediate
//
// BUILD ORDER: Module #2 — straightforward combinational decode.
// =============================================================================

import simd_defs::*;

module instruction_decoder (
    input  logic [INSTR_W-1:0]     instr,
    input  logic                   instr_valid,

    output logic [OPCODE_W-1:0]    opcode,
    output logic [REG_ADDR_W-1:0]  vdst,
    output logic [REG_ADDR_W-1:0]  vsrc0,
    output logic [REG_ADDR_W-1:0]  vsrc1,
    output logic [IMM_W-1:0]       imm,
    output logic                   is_cmp,      // 1 if instruction is a compare (updates exec mask)
    output logic                   uses_imm,    // 1 if instruction uses immediate instead of vsrc1
    output logic                   writes_vrf   // 1 if instruction writes to vector register file
);

    // --- Field extraction ---
    assign opcode = instr[31:27];
    assign vdst   = instr[26:22];
    assign vsrc1  = instr[21:17];
    assign vsrc0  = instr[16:12];
    assign imm    = instr[11:0];

    // --- Decode flags ---
    always_comb begin
        is_cmp     = 1'b0;
        uses_imm   = 1'b0;
        writes_vrf = 1'b0;

        if (instr_valid) begin
            case (opcode)
                // Compare ops: update exec mask, do NOT write VRF
                OP_CMP_EQ,
                OP_CMP_GT,
                OP_CMP_LT: begin
                    is_cmp     = 1'b1;
                    writes_vrf = 1'b0;
                end

                // Immediate ops: use imm field instead of vsrc1
                OP_MOV_IMM: begin
                    uses_imm   = 1'b1;
                    writes_vrf = 1'b1;
                end
                OP_ADD_IMM: begin
                    uses_imm   = 1'b1;
                    writes_vrf = 1'b1;
                end

                // NOP: no writes
                OP_NOP: begin
                    writes_vrf = 1'b0;
                end

                // All other ALU ops: write result to vdst
                default: begin
                    writes_vrf = 1'b1;
                end
            endcase
        end
    end

endmodule
