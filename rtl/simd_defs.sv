// =============================================================================
// simd_defs.sv — Shared parameters, types, and opcode definitions
// =============================================================================

package simd_defs;

    // ---------- Design parameters ----------
    parameter NUM_LANES   = 8;
    parameter DATA_WIDTH  = 32;
    parameter NUM_REGS    = 32;
    parameter OPCODE_W    = 5;
    parameter REG_ADDR_W  = 5;
    parameter IMM_W       = 12;
    parameter INSTR_W     = 32;

    // ---------- Opcode encoding ----------
    typedef enum logic [OPCODE_W-1:0] {
        OP_ADD      = 5'h00,
        OP_SUB      = 5'h01,
        OP_MUL_LO   = 5'h02,
        OP_MUL_HI   = 5'h03,
        OP_AND      = 5'h04,
        OP_OR       = 5'h05,
        OP_XOR      = 5'h06,
        OP_NOT      = 5'h07,
        OP_SHL      = 5'h08,
        OP_SHR      = 5'h09,
        OP_SRA      = 5'h0A,
        OP_MIN      = 5'h0B,
        OP_MAX      = 5'h0C,
        OP_ABS      = 5'h0D,
        OP_MOV      = 5'h0E,
        OP_CMP_EQ   = 5'h0F,
        OP_CMP_GT   = 5'h10,
        OP_CMP_LT   = 5'h11,
        OP_MOV_IMM  = 5'h12,
        OP_ADD_IMM  = 5'h13,
        OP_NOP      = 5'h14
    } opcode_t;

    // ---------- Instruction field extraction ----------
    //  31:27  opcode
    //  26:22  vdst
    //  21:17  vsrc1
    //  16:12  vsrc0
    //  11:0   immediate

endpackage
