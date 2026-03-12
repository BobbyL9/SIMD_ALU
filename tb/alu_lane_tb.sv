`timescale 1ns/1ps

import simd_defs::*;

module alu_lane_tb;
    localparam int DATA_WIDTH = simd_defs::DATA_WIDTH;
    localparam int IMM_W      = simd_defs::IMM_W;
    localparam int OPCODE_W   = simd_defs::OPCODE_W;

    logic [OPCODE_W-1:0]   opcode;
    logic [DATA_WIDTH-1:0] src_a;
    logic [DATA_WIDTH-1:0] src_b;
    logic [IMM_W-1:0]      imm;
    logic [DATA_WIDTH-1:0] result;
    logic                  cmp_flag;

    alu_lane #(
        .DATA_WIDTH(DATA_WIDTH),
        .IMM_W(IMM_W),
        .OPCODE_W(OPCODE_W)
    ) dut (
        .opcode(opcode),
        .src_a(src_a),
        .src_b(src_b),
        .imm(imm),
        .result(result),
        .cmp_flag(cmp_flag)
    );

    initial begin
        $dumpfile("build/alu_lane.vcd");
        $dumpvars(0, alu_lane_tb);

        // TODO: Add directed test vectors here.
        // Example flow:
        // 1) Drive opcode/src_a/src_b/imm
        // 2) Wait #1
        // 3) Check result/cmp_flag with if/assert

        opcode = OP_ADD;
        src_a = 32'h0000_0005;
        src_b = 32'h0000_0003;
        imm   = '0;
        #1;
        if (result !== 32'h0000_0008) $error("ADD failed: expected 8, got %h", result);

        opcode = OP_SUB;
        src_a = 32'h0000_0005;
        src_b = 32'h0000_0003;
        imm   = '0;
        #1;
        if (result !== 32'h0000_0002) $error("SUB failed: expected 2, got %h", result);
        $finish;
    end
endmodule
