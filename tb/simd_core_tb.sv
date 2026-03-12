// =============================================================================
// simd_core_tb.sv — Integration testbench for SIMD vector ALU core
// =============================================================================
// Tests:
//   1. Load vector registers with known data via testbench write port
//   2. Issue arithmetic instructions and verify results
//   3. Test exec mask behavior (compare → masked execution)
//   4. Test immediate operations
//   5. Verify pipeline timing
//
// Self-checking: prints PASS/FAIL per test and a summary at the end.
// Generates VCD waveform file for GTKWave inspection.
// =============================================================================

`timescale 1ns / 1ps

import simd_defs::*;

module simd_core_tb;

    // =========================================================================
    // Parameters
    // =========================================================================
    localparam NUM_LANES  = simd_defs::NUM_LANES;
    localparam DATA_WIDTH = simd_defs::DATA_WIDTH;
    localparam CLK_PERIOD = 10;  // 100 MHz (adjust for your target)

    // =========================================================================
    // DUT signals
    // =========================================================================
    logic                   clk;
    logic                   rst_n;
    logic [INSTR_W-1:0]     instr;
    logic                   instr_valid;
    logic                   mask_save, mask_restore, mask_invert, mask_reset;
    logic                   pipeline_stall;
    logic [NUM_LANES-1:0]   exec_mask_out;

    // Testbench VRF write port
    logic                   tb_wr_en;
    logic [REG_ADDR_W-1:0]  tb_wr_addr;
    logic [DATA_WIDTH-1:0]  tb_wr_data [NUM_LANES];
    logic [NUM_LANES-1:0]   tb_wr_mask;

    // Test tracking
    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;

    // =========================================================================
    // DUT instantiation
    // =========================================================================
    simd_core #(
        .NUM_LANES  (NUM_LANES),
        .DATA_WIDTH (DATA_WIDTH)
    ) dut (
        .clk            (clk),
        .rst_n          (rst_n),
        .instr          (instr),
        .instr_valid    (instr_valid),
        .mask_save      (mask_save),
        .mask_restore   (mask_restore),
        .mask_invert    (mask_invert),
        .mask_reset     (mask_reset),
        .pipeline_stall (pipeline_stall),
        .exec_mask_out  (exec_mask_out),
        .tb_wr_en       (tb_wr_en),
        .tb_wr_addr     (tb_wr_addr),
        .tb_wr_data     (tb_wr_data),
        .tb_wr_mask     (tb_wr_mask)
    );

    // =========================================================================
    // Clock generation
    // =========================================================================
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // =========================================================================
    // VCD dump
    // =========================================================================
    initial begin
        $dumpfile("simd_core.vcd");
        $dumpvars(0, simd_core_tb);
    end

    // =========================================================================
    // Helper tasks
    // =========================================================================

    // Build a 32-bit instruction word
    function automatic logic [INSTR_W-1:0] make_instr(
        input logic [OPCODE_W-1:0]   op,
        input logic [REG_ADDR_W-1:0] dst,
        input logic [REG_ADDR_W-1:0] s1,
        input logic [REG_ADDR_W-1:0] s0,
        input logic [IMM_W-1:0]      im
    );
        return {op, dst, s1, s0, im};
    endfunction

    // Write a vector register via testbench port
    task automatic tb_write_vreg(
        input logic [REG_ADDR_W-1:0] addr,
        input int values [NUM_LANES]
    );
        @(posedge clk);
        tb_wr_en   <= 1'b1;
        tb_wr_addr <= addr;
        tb_wr_mask <= {NUM_LANES{1'b1}};
        for (int i = 0; i < NUM_LANES; i++) begin
            tb_wr_data[i] <= values[i];
        end
        @(posedge clk);
        tb_wr_en <= 1'b0;
    endtask

    // Issue an instruction and wait for it to complete the pipeline
    task automatic issue_instr(input logic [INSTR_W-1:0] enc_instr);
        @(posedge clk);
        instr       <= enc_instr;
        instr_valid <= 1'b1;
        @(posedge clk);
        instr_valid <= 1'b0;
        instr       <= '0;
        // Wait for pipeline: ID(1) + EX(1) + WB(1) = 3 cycles, plus 1 for
        // the write to settle
        repeat(3) @(posedge clk);
    endtask

    // Read a register value from the VRF (via hierarchical access)
    function automatic logic [DATA_WIDTH-1:0] read_vreg(
        input int reg_idx,
        input int lane_idx
    );
        return dut.u_vrf.regs[reg_idx][lane_idx];
    endfunction

    // Check a full vector register against expected values
    task automatic check_vreg(
        input string test_name,
        input int reg_idx,
        input int expected [NUM_LANES]
    );
        logic pass;
        pass = 1;
        test_count++;

        for (int i = 0; i < NUM_LANES; i++) begin
            if (read_vreg(reg_idx, i) !== expected[i]) begin
                $display("  FAIL lane %0d: got 0x%08h, expected 0x%08h",
                         i, read_vreg(reg_idx, i), expected[i]);
                pass = 0;
            end
        end

        if (pass) begin
            $display("[PASS] %s", test_name);
            pass_count++;
        end else begin
            $display("[FAIL] %s", test_name);
            fail_count++;
        end
    endtask

    // Check specific lanes of a vector register (for masked operation tests)
    task automatic check_vreg_lanes(
        input string test_name,
        input int reg_idx,
        input int expected [NUM_LANES],
        input logic [NUM_LANES-1:0] check_mask  // only check lanes where mask=1
    );
        logic pass;
        pass = 1;
        test_count++;

        for (int i = 0; i < NUM_LANES; i++) begin
            if (check_mask[i]) begin
                if (read_vreg(reg_idx, i) !== expected[i]) begin
                    $display("  FAIL lane %0d: got 0x%08h, expected 0x%08h",
                             i, read_vreg(reg_idx, i), expected[i]);
                    pass = 0;
                end
            end
        end

        if (pass) begin
            $display("[PASS] %s", test_name);
            pass_count++;
        end else begin
            $display("[FAIL] %s", test_name);
            fail_count++;
        end
    endtask

    // =========================================================================
    // Test sequence
    // =========================================================================
    initial begin
        // --- Initialize signals ---
        rst_n        = 0;
        instr        = '0;
        instr_valid  = 0;
        mask_save    = 0;
        mask_restore = 0;
        mask_invert  = 0;
        mask_reset   = 0;
        tb_wr_en     = 0;
        tb_wr_addr   = '0;
        tb_wr_mask   = '0;
        for (int i = 0; i < NUM_LANES; i++) tb_wr_data[i] = '0;

        // --- Reset ---
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("===========================================");
        $display("  SIMD Vector ALU Core — Testbench Start");
        $display("===========================================");

        // =====================================================================
        // TEST 1: V_ADD — basic vector addition
        // =====================================================================
        begin
            int v0_data [NUM_LANES] = '{1, 2, 3, 4, 5, 6, 7, 8};
            int v1_data [NUM_LANES] = '{10, 20, 30, 40, 50, 60, 70, 80};
            int expected [NUM_LANES] = '{11, 22, 33, 44, 55, 66, 77, 88};

            tb_write_vreg(0, v0_data);   // v0 = [1..8]
            tb_write_vreg(1, v1_data);   // v1 = [10..80]

            // V_ADD v2, v0, v1  (opcode=00, dst=2, src1=1, src0=0, imm=0)
            issue_instr(make_instr(OP_ADD, 5'd2, 5'd1, 5'd0, 12'd0));

            check_vreg("V_ADD v2, v0, v1", 2, expected);
        end

        // =====================================================================
        // TEST 2: V_SUB — vector subtraction
        // =====================================================================
        begin
            int expected [NUM_LANES] = '{9, 18, 27, 36, 45, 54, 63, 72};

            // V_SUB v3, v1, v0
            issue_instr(make_instr(OP_SUB, 5'd3, 5'd0, 5'd1, 12'd0));

            check_vreg("V_SUB v3, v1, v0", 3, expected);
        end

        // =====================================================================
        // TEST 3: V_AND — bitwise AND
        // =====================================================================
        begin
            int va [NUM_LANES] = '{32'hFF00FF00, 32'hFF00FF00, 32'hFF00FF00, 32'hFF00FF00,
                                   32'hFF00FF00, 32'hFF00FF00, 32'hFF00FF00, 32'hFF00FF00};
            int vb [NUM_LANES] = '{32'h0F0F0F0F, 32'h0F0F0F0F, 32'h0F0F0F0F, 32'h0F0F0F0F,
                                   32'h0F0F0F0F, 32'h0F0F0F0F, 32'h0F0F0F0F, 32'h0F0F0F0F};
            int expected [NUM_LANES] = '{32'h0F000F00, 32'h0F000F00, 32'h0F000F00, 32'h0F000F00,
                                         32'h0F000F00, 32'h0F000F00, 32'h0F000F00, 32'h0F000F00};

            tb_write_vreg(5'd4, va);
            tb_write_vreg(5'd5, vb);

            issue_instr(make_instr(OP_AND, 5'd6, 5'd5, 5'd4, 12'd0));

            check_vreg("V_AND v6, v4, v5", 6, expected);
        end

        // =====================================================================
        // TEST 4: V_MOV_IMM — load immediate into all lanes
        // =====================================================================
        begin
            int expected [NUM_LANES] = '{42, 42, 42, 42, 42, 42, 42, 42};

            // V_MOV_IMM v7, #42
            issue_instr(make_instr(OP_MOV_IMM, 5'd7, 5'd0, 5'd0, 12'd42));

            check_vreg("V_MOV_IMM v7, #42", 7, expected);
        end

        // =====================================================================
        // TEST 5: Exec mask — compare + masked add
        // =====================================================================
        // v0 = [1,2,3,4,5,6,7,8], v1 = [10,20,30,40,50,60,70,80] (from Test 1)
        // Compare v0 > 4 → exec_mask should be 8'b11110000 (lanes 4-7 active)
        // Then V_ADD with mask → only active lanes should update
        begin
            // Load a constant 4 into v8 for comparison
            int v_four [NUM_LANES] = '{4, 4, 4, 4, 4, 4, 4, 4};
            tb_write_vreg(5'd8, v_four);

            // V_CMP_GT v0, v8  → sets exec_mask where v0[lane] > 4
            issue_instr(make_instr(OP_CMP_GT, 5'd0, 5'd8, 5'd0, 12'd0));

            // Now exec_mask should be 8'b11110000 (lanes 4,5,6,7 have v0 > 4)
            $display("  exec_mask after CMP_GT: %b (expect 11110000)", exec_mask_out);

            // Clear v9 first
            begin
                int zeros [NUM_LANES] = '{0, 0, 0, 0, 0, 0, 0, 0};
                tb_write_vreg(5'd9, zeros);
            end

            // V_ADD v9, v0, v1 — should only write lanes 4-7
            issue_instr(make_instr(OP_ADD, 5'd9, 5'd1, 5'd0, 12'd0));

            begin
                int expected [NUM_LANES] = '{0, 0, 0, 0, 55, 66, 77, 88};
                check_vreg("V_ADD v9 (masked, lanes 4-7 only)", 9, expected);
            end

            // Restore full mask for subsequent tests
            @(posedge clk);
            mask_reset <= 1'b1;
            @(posedge clk);
            mask_reset <= 1'b0;
            repeat(2) @(posedge clk);
        end

        // =====================================================================
        // Summary
        // =====================================================================
        $display("");
        $display("===========================================");
        $display("  Test Summary: %0d / %0d passed", pass_count, test_count);
        if (fail_count == 0)
            $display("  ALL TESTS PASSED");
        else
            $display("  %0d TESTS FAILED", fail_count);
        $display("===========================================");

        #100;
        $finish;
    end

    // =========================================================================
    // Timeout watchdog
    // =========================================================================
    initial begin
        #100000;
        $display("ERROR: Simulation timed out!");
        $finish;
    end

endmodule
