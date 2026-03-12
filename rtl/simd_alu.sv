// =============================================================================
// simd_alu.sv — Multi-lane SIMD ALU wrapper
// =============================================================================
// Instantiates NUM_LANES alu_lane modules and fans out the operand vectors.
// All lanes receive the same opcode and immediate; each lane gets its own
// slice of the source vectors (src_a[lane], src_b[lane]).
//
// Outputs:
//   - result vector (one 32-bit result per lane)
//   - cmp_flags vector (one compare bit per lane, for lane_mask_unit)
//
// BUILD ORDER: Module #5 — wire up after alu_lane is tested.
// =============================================================================

import simd_defs::*;

module simd_alu #(
    parameter NUM_LANES  = simd_defs::NUM_LANES,
    parameter DATA_WIDTH = simd_defs::DATA_WIDTH
)(
    input  logic [OPCODE_W-1:0]    opcode,
    input  logic [IMM_W-1:0]       imm,

    // Vector operands — unpacked arrays, one element per lane
    input  logic [DATA_WIDTH-1:0]  src_a [NUM_LANES],
    input  logic [DATA_WIDTH-1:0]  src_b [NUM_LANES],

    // Vector result
    output logic [DATA_WIDTH-1:0]  result [NUM_LANES],

    // Per-lane comparison flags (for exec mask updates)
    output logic [NUM_LANES-1:0]   cmp_flags
);

    // --- Instantiate one ALU per lane ---
    genvar i;
    generate
        for (i = 0; i < NUM_LANES; i++) begin : gen_lanes
            alu_lane #(
                .DATA_WIDTH(DATA_WIDTH)
            ) u_lane (
                .opcode   (opcode),
                .src_a    (src_a[i]),
                .src_b    (src_b[i]),
                .imm      (imm),
                .result   (result[i]),
                .cmp_flag (cmp_flags[i])
            );
        end
    endgenerate

endmodule
