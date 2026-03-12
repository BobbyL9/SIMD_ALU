// =============================================================================
// pipeline_control.sv — Pipeline registers, hazard detection, stall logic
// =============================================================================
// Manages the 3-stage pipeline (ID → EX → WB) with:
//   - Pipeline registers between stages
//   - RAW hazard detection (read-after-write on vector registers)
//   - Stall signal generation
//   - Valid bit propagation (bubble insertion on stalls)
//
// Hazard policy (simple stall):
//   If the instruction in ID reads a register being written by the
//   instruction in EX or WB, insert a stall (hold ID, insert bubble into EX).
//
// BUILD ORDER: Module #6 — add after basic datapath works without pipelining.
// =============================================================================

import simd_defs::*;

module pipeline_control (
    input  logic                   clk,
    input  logic                   rst_n,

    // Current instruction decode info (ID stage)
    input  logic [REG_ADDR_W-1:0]  id_vsrc0,
    input  logic [REG_ADDR_W-1:0]  id_vsrc1,
    input  logic                   id_valid,

    // EX stage destination
    input  logic [REG_ADDR_W-1:0]  ex_vdst,
    input  logic                   ex_writes_vrf,
    input  logic                   ex_valid,

    // WB stage destination
    input  logic [REG_ADDR_W-1:0]  wb_vdst,
    input  logic                   wb_writes_vrf,
    input  logic                   wb_valid,

    // Control outputs
    output logic                   stall,          // 1 = hold ID stage, insert bubble
    output logic                   flush_ex        // 1 = flush EX stage (bubble)
);

    // --- RAW hazard detection ---
    logic hazard_ex_src0, hazard_ex_src1;
    logic hazard_wb_src0, hazard_wb_src1;

    assign hazard_ex_src0 = ex_valid && ex_writes_vrf && (ex_vdst == id_vsrc0);
    assign hazard_ex_src1 = ex_valid && ex_writes_vrf && (ex_vdst == id_vsrc1);
    assign hazard_wb_src0 = wb_valid && wb_writes_vrf && (wb_vdst == id_vsrc0);
    assign hazard_wb_src1 = wb_valid && wb_writes_vrf && (wb_vdst == id_vsrc1);

    logic raw_hazard;
    assign raw_hazard = id_valid && (hazard_ex_src0 || hazard_ex_src1 ||
                                     hazard_wb_src0 || hazard_wb_src1);

    // --- Stall & flush ---
    assign stall    = raw_hazard;
    assign flush_ex = raw_hazard;   // Insert bubble into EX when stalling

    // TODO (optimization): Add result forwarding paths from WB→ID to reduce
    // stalls. With forwarding, only EX hazards require stalls (1 cycle instead
    // of potentially 2).

endmodule
