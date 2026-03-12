// =============================================================================
// alu_lane.sv — Single SIMD ALU lane
// =============================================================================
// Each lane performs a 32-bit operation selected by opcode.
// Multiply uses full 64-bit product so MUL_LO and MUL_HI can select halves.
// Compare operations output a 1-bit cmp_flag for the lane mask unit.
//
// BUILD ORDER: This is module #1 — implement and test this first.
// =============================================================================

import simd_defs::*;

module alu_lane #(
    parameter DATA_WIDTH = simd_defs::DATA_WIDTH,
    parameter IMM_W      = simd_defs::IMM_W,
    parameter OPCODE_W   = simd_defs::OPCODE_W
)(
    input  logic [OPCODE_W-1:0]    opcode,
    input  logic [DATA_WIDTH-1:0]  src_a,      // vsrc0 data for this lane
    input  logic [DATA_WIDTH-1:0]  src_b,      // vsrc1 data for this lane
    input  logic [IMM_W-1:0]       imm,        // immediate field
    output logic [DATA_WIDTH-1:0]  result,
    output logic                   cmp_flag    // comparison result (for exec mask)
);

    // Sign-extend immediate to DATA_WIDTH
    logic [DATA_WIDTH-1:0] imm_sext;
    assign imm_sext = {{(DATA_WIDTH-IMM_W){imm[IMM_W-1]}}, imm};

    // Full 64-bit multiply product
    logic [2*DATA_WIDTH-1:0] mul_product;
    // TODO: For FPGA synthesis, add (* use_dsp = "yes" *) attribute here
    assign mul_product = $signed(src_a) * $signed(src_b);

    always_comb begin
        result   = '0;
        cmp_flag = 1'b0;

        case (opcode)
            OP_ADD:     result = src_a + src_b;
            OP_SUB:     result = src_a - src_b;
            OP_MUL_LO:  result = mul_product[DATA_WIDTH-1:0];
            OP_MUL_HI:  result = mul_product[2*DATA_WIDTH-1:DATA_WIDTH];
            OP_AND:     result = src_a & src_b;
            OP_OR:      result = src_a | src_b;
            OP_XOR:     result = src_a ^ src_b;
            OP_NOT:     result = ~src_a;
            OP_SHL:     result = src_a << src_b[4:0];
            OP_SHR:     result = src_a >> src_b[4:0];
            OP_SRA:     result = $signed(src_a) >>> src_b[4:0];
            OP_MIN:     result = ($signed(src_a) < $signed(src_b)) ? src_a : src_b;
            OP_MAX:     result = ($signed(src_a) > $signed(src_b)) ? src_a : src_b;
            OP_ABS:     result = ($signed(src_a) < 0) ? (~src_a + 1'b1) : src_a;
            OP_MOV:     result = src_a;

            OP_CMP_EQ: begin
                cmp_flag = (src_a == src_b);
                result   = '0;
            end
            OP_CMP_GT: begin
                cmp_flag = ($signed(src_a) > $signed(src_b));
                result   = '0;
            end
            OP_CMP_LT: begin
                cmp_flag = ($signed(src_a) < $signed(src_b));
                result   = '0;
            end

            OP_MOV_IMM: result = imm_sext;
            OP_ADD_IMM: result = src_a + imm_sext;
            OP_NOP:     result = '0;

            default:    result = '0;
        endcase
    end

endmodule
