// =============================================================================
// lane_mask_unit.sv — EXEC mask management
// =============================================================================
// Manages the execution mask that controls which SIMD lanes are active.
//
// In AMD GPUs, the EXEC register is a bitmask where each bit corresponds to
// one lane/thread. Compare instructions write to EXEC, and all subsequent
// vector operations only affect lanes where EXEC[lane]=1.
//
// Features:
//   - Set mask from comparison results (8-bit vector of per-lane cmp_flags)
//   - Save/restore mask (1-deep stack for simple if/else nesting)
//   - Reset to all-ones (all lanes active)
//
// BUILD ORDER: Module #4 — test mask set/clear/save/restore flows.
// =============================================================================

import simd_defs::*;

module lane_mask_unit #(
    parameter NUM_LANES = simd_defs::NUM_LANES
)(
    input  logic                   clk,
    input  logic                   rst_n,

    // From instruction decoder
    input  logic                   is_cmp,         // current instruction is a compare
    input  logic                   mask_save,       // save current mask to stack
    input  logic                   mask_restore,    // restore mask from stack
    input  logic                   mask_invert,     // invert current mask (for else branch)
    input  logic                   mask_reset,      // reset mask to all-ones

    // From ALU lanes — comparison results
    input  logic [NUM_LANES-1:0]   cmp_flags,      // per-lane comparison output

    // Output — current execution mask
    output logic [NUM_LANES-1:0]   exec_mask
);

    // Saved mask (1-deep stack for if/else support)
    logic [NUM_LANES-1:0] saved_mask;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            exec_mask  <= {NUM_LANES{1'b1}};   // All lanes active after reset
            saved_mask <= {NUM_LANES{1'b1}};
        end else begin
            // Priority: reset > restore > save > invert > cmp_set
            if (mask_reset) begin
                exec_mask <= {NUM_LANES{1'b1}};
            end else if (mask_restore) begin
                exec_mask <= saved_mask;
            end else if (mask_save) begin
                saved_mask <= exec_mask;
            end else if (mask_invert) begin
                exec_mask <= ~exec_mask;
            end else if (is_cmp) begin
                exec_mask <= cmp_flags;
            end
        end
    end

endmodule
