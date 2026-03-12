// =============================================================================
// simd_core.sv — Top-level SIMD vector ALU core
// =============================================================================
// Integrates all sub-modules into a 3-stage pipelined SIMD vector processor:
//
//   Stage 1 (ID):  Decode instruction, read vector register file
//   Stage 2 (EX):  Execute on all SIMD lanes in parallel
//   Stage 3 (WB):  Write results back to VRF (masked by exec_mask)
//
// Pipeline registers sit between stages. The pipeline_control module
// detects RAW hazards and inserts stalls as needed.
//
// BUILD ORDER: Module #7 — final integration, bring everything together.
// =============================================================================

import simd_defs::*;

module simd_core #(
    parameter NUM_LANES  = simd_defs::NUM_LANES,
    parameter DATA_WIDTH = simd_defs::DATA_WIDTH,
    parameter NUM_REGS   = simd_defs::NUM_REGS
)(
    input  logic                   clk,
    input  logic                   rst_n,

    // Instruction input
    input  logic [INSTR_W-1:0]     instr,
    input  logic                   instr_valid,

    // Lane mask control (directly exposed for testbench control)
    input  logic                   mask_save,
    input  logic                   mask_restore,
    input  logic                   mask_invert,
    input  logic                   mask_reset,

    // Status / debug outputs
    output logic                   pipeline_stall,
    output logic [NUM_LANES-1:0]   exec_mask_out,

    // Direct VRF write port for testbench initialization
    input  logic                   tb_wr_en,
    input  logic [REG_ADDR_W-1:0]  tb_wr_addr,
    input  logic [DATA_WIDTH-1:0]  tb_wr_data [NUM_LANES],
    input  logic [NUM_LANES-1:0]   tb_wr_mask
);

    // =========================================================================
    // Signal declarations
    // =========================================================================

    // --- Instruction Decoder outputs ---
    logic [OPCODE_W-1:0]    id_opcode;
    logic [REG_ADDR_W-1:0]  id_vdst, id_vsrc0, id_vsrc1;
    logic [IMM_W-1:0]       id_imm;
    logic                   id_is_cmp, id_uses_imm, id_writes_vrf;

    // --- VRF read data ---
    logic [DATA_WIDTH-1:0]  vrf_rd_a [NUM_LANES];
    logic [DATA_WIDTH-1:0]  vrf_rd_b [NUM_LANES];

    // --- ID → EX pipeline registers ---
    logic                   ex_valid;
    logic [OPCODE_W-1:0]    ex_opcode;
    logic [REG_ADDR_W-1:0]  ex_vdst;
    logic [IMM_W-1:0]       ex_imm;
    logic                   ex_is_cmp;
    logic                   ex_writes_vrf;
    logic [DATA_WIDTH-1:0]  ex_src_a [NUM_LANES];
    logic [DATA_WIDTH-1:0]  ex_src_b [NUM_LANES];

    // --- SIMD ALU outputs ---
    logic [DATA_WIDTH-1:0]  alu_result [NUM_LANES];
    logic [NUM_LANES-1:0]   alu_cmp_flags;

    // --- EX → WB pipeline registers ---
    logic                   wb_valid;
    logic [REG_ADDR_W-1:0]  wb_vdst;
    logic                   wb_writes_vrf;
    logic                   wb_is_cmp;
    logic [DATA_WIDTH-1:0]  wb_result [NUM_LANES];
    logic [NUM_LANES-1:0]   wb_cmp_flags;

    // --- Exec mask ---
    logic [NUM_LANES-1:0]   exec_mask;
    assign exec_mask_out = exec_mask;

    // --- Pipeline control ---
    logic stall, flush_ex;
    assign pipeline_stall = stall;

    // --- VRF write mux (WB stage vs testbench) ---
    logic                   vrf_wr_en;
    logic [REG_ADDR_W-1:0]  vrf_wr_addr;
    logic [DATA_WIDTH-1:0]  vrf_wr_data [NUM_LANES];
    logic [NUM_LANES-1:0]   vrf_wr_mask;

    // =========================================================================
    // Module instantiations
    // =========================================================================

    // --- Instruction Decoder ---
    instruction_decoder u_decoder (
        .instr       (instr),
        .instr_valid (instr_valid && !stall),  // suppress decode during stall
        .opcode      (id_opcode),
        .vdst        (id_vdst),
        .vsrc0       (id_vsrc0),
        .vsrc1       (id_vsrc1),
        .imm         (id_imm),
        .is_cmp      (id_is_cmp),
        .uses_imm    (id_uses_imm),
        .writes_vrf  (id_writes_vrf)
    );

    // --- Vector Register File ---
    vector_register_file #(
        .NUM_LANES  (NUM_LANES),
        .DATA_WIDTH (DATA_WIDTH),
        .NUM_REGS   (NUM_REGS)
    ) u_vrf (
        .clk       (clk),
        .rst_n     (rst_n),
        .rd_addr_a (id_vsrc0),
        .rd_data_a (vrf_rd_a),
        .rd_addr_b (id_vsrc1),
        .rd_data_b (vrf_rd_b),
        .wr_en     (vrf_wr_en),
        .wr_addr   (vrf_wr_addr),
        .wr_data   (vrf_wr_data),
        .wr_mask   (vrf_wr_mask)
    );

    // --- SIMD ALU ---
    simd_alu #(
        .NUM_LANES  (NUM_LANES),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_simd_alu (
        .opcode    (ex_opcode),
        .imm       (ex_imm),
        .src_a     (ex_src_a),
        .src_b     (ex_src_b),
        .result    (alu_result),
        .cmp_flags (alu_cmp_flags)
    );

    // --- Lane Mask Unit ---
    lane_mask_unit #(
        .NUM_LANES (NUM_LANES)
    ) u_mask (
        .clk          (clk),
        .rst_n        (rst_n),
        .is_cmp       (wb_valid && wb_is_cmp),
        .mask_save    (mask_save),
        .mask_restore (mask_restore),
        .mask_invert  (mask_invert),
        .mask_reset   (mask_reset),
        .cmp_flags    (wb_cmp_flags),
        .exec_mask    (exec_mask)
    );

    // --- Pipeline Control ---
    pipeline_control u_pipe_ctrl (
        .clk           (clk),
        .rst_n         (rst_n),
        .id_vsrc0      (id_vsrc0),
        .id_vsrc1      (id_vsrc1),
        .id_valid      (instr_valid && !stall),
        .ex_vdst       (ex_vdst),
        .ex_writes_vrf (ex_writes_vrf),
        .ex_valid      (ex_valid),
        .wb_vdst       (wb_vdst),
        .wb_writes_vrf (wb_writes_vrf),
        .wb_valid      (wb_valid),
        .stall         (stall),
        .flush_ex      (flush_ex)
    );

    // =========================================================================
    // VRF write mux: testbench init OR writeback
    // =========================================================================
    always_comb begin
        if (tb_wr_en) begin
            vrf_wr_en   = 1'b1;
            vrf_wr_addr = tb_wr_addr;
            vrf_wr_data = tb_wr_data;
            vrf_wr_mask = tb_wr_mask;
        end else if (wb_valid && wb_writes_vrf) begin
            vrf_wr_en   = 1'b1;
            vrf_wr_addr = wb_vdst;
            vrf_wr_data = wb_result;
            vrf_wr_mask = exec_mask;       // write only active lanes
        end else begin
            vrf_wr_en   = 1'b0;
            vrf_wr_addr = '0;
            vrf_wr_data = '{default: '0};
            vrf_wr_mask = '0;
        end
    end

    // =========================================================================
    // Pipeline registers
    // =========================================================================

    // --- ID → EX ---
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ex_valid      <= 1'b0;
            ex_opcode     <= OP_NOP;
            ex_vdst       <= '0;
            ex_imm        <= '0;
            ex_is_cmp     <= 1'b0;
            ex_writes_vrf <= 1'b0;
            for (int i = 0; i < NUM_LANES; i++) begin
                ex_src_a[i] <= '0;
                ex_src_b[i] <= '0;
            end
        end else if (flush_ex) begin
            // Insert bubble
            ex_valid      <= 1'b0;
            ex_opcode     <= OP_NOP;
            ex_writes_vrf <= 1'b0;
            ex_is_cmp     <= 1'b0;
        end else if (!stall) begin
            ex_valid      <= instr_valid;
            ex_opcode     <= id_opcode;
            ex_vdst       <= id_vdst;
            ex_imm        <= id_imm;
            ex_is_cmp     <= id_is_cmp;
            ex_writes_vrf <= id_writes_vrf;
            for (int i = 0; i < NUM_LANES; i++) begin
                ex_src_a[i] <= vrf_rd_a[i];
                ex_src_b[i] <= vrf_rd_b[i];
            end
        end
        // If stall && !flush_ex: hold EX register values (but this shouldn't
        // happen with current logic since stall implies flush_ex)
    end

    // --- EX → WB ---
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wb_valid      <= 1'b0;
            wb_vdst       <= '0;
            wb_writes_vrf <= 1'b0;
            wb_is_cmp     <= 1'b0;
            wb_cmp_flags  <= '0;
            for (int i = 0; i < NUM_LANES; i++) begin
                wb_result[i] <= '0;
            end
        end else begin
            wb_valid      <= ex_valid;
            wb_vdst       <= ex_vdst;
            wb_writes_vrf <= ex_writes_vrf;
            wb_is_cmp     <= ex_is_cmp;
            wb_cmp_flags  <= alu_cmp_flags;
            for (int i = 0; i < NUM_LANES; i++) begin
                wb_result[i] <= alu_result[i];
            end
        end
    end

endmodule
