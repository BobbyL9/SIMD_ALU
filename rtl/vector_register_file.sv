// =============================================================================
// vector_register_file.sv — 2-Read, 1-Write vector register file
// =============================================================================
// Stores NUM_REGS vector registers, each NUM_LANES wide × DATA_WIDTH bits.
// Supports 2 simultaneous reads and 1 masked write per cycle.
//
// Write masking: Only lanes where exec_mask[lane]=1 are updated on write.
// This implements the GPU paradigm where masked-off threads retain their
// previous register values.
//
// BUILD ORDER: Module #3 — test with writes + masked writes + reads.
// =============================================================================

import simd_defs::*;

module vector_register_file #(
    parameter NUM_LANES  = simd_defs::NUM_LANES,
    parameter DATA_WIDTH = simd_defs::DATA_WIDTH,
    parameter NUM_REGS   = simd_defs::NUM_REGS,
    parameter ADDR_W     = simd_defs::REG_ADDR_W
)(
    input  logic                    clk,
    input  logic                    rst_n,

    // Read port A (vsrc0)
    input  logic [ADDR_W-1:0]       rd_addr_a,
    output logic [DATA_WIDTH-1:0]   rd_data_a [NUM_LANES],

    // Read port B (vsrc1)
    input  logic [ADDR_W-1:0]       rd_addr_b,
    output logic [DATA_WIDTH-1:0]   rd_data_b [NUM_LANES],

    // Write port
    input  logic                    wr_en,
    input  logic [ADDR_W-1:0]       wr_addr,
    input  logic [DATA_WIDTH-1:0]   wr_data [NUM_LANES],
    input  logic [NUM_LANES-1:0]    wr_mask          // exec mask: only write lanes where mask=1
);

    // --- Storage: NUM_REGS × NUM_LANES × DATA_WIDTH ---
    logic [DATA_WIDTH-1:0] regs [NUM_REGS][NUM_LANES];

    // --- Read (combinational) ---
    // Reads are unmasked — all lanes read regardless of exec mask
    genvar lane;
    generate
        for (lane = 0; lane < NUM_LANES; lane++) begin : gen_read
            assign rd_data_a[lane] = regs[rd_addr_a][lane];
            assign rd_data_b[lane] = regs[rd_addr_b][lane];
        end
    endgenerate

    // --- Write (synchronous, masked) ---
    integer i;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Reset all registers to zero
            for (int r = 0; r < NUM_REGS; r++) begin
                for (int l = 0; l < NUM_LANES; l++) begin
                    regs[r][l] <= '0;
                end
            end
        end else if (wr_en) begin
            for (i = 0; i < NUM_LANES; i++) begin
                if (wr_mask[i]) begin
                    regs[wr_addr][i] <= wr_data[i];
                end
            end
        end
    end

    // --- Debug: direct read port for testbench access ---
    // Usage: vrf_inst.read_reg(reg_idx, lane_idx)
    // This is for verification only — not synthesizable in all tools
    function automatic logic [DATA_WIDTH-1:0] read_reg(
        input int reg_idx,
        input int lane_idx
    );
        return regs[reg_idx][lane_idx];
    endfunction

endmodule
