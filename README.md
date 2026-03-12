# GPU-Style SIMD Vector ALU

A parameterized SIMD (Single Instruction, Multiple Data) vector ALU inspired by AMD Radeon GCN/RDNA architecture, implemented in SystemVerilog.

---

## Table of Contents

1. [What Is a GPU SIMD ALU?](#1-what-is-a-gpu-simd-alu)
2. [Instruction Set Architecture](#2-instruction-set-architecture)
3. [Vector Register File](#3-vector-register-file)
4. [Lane Masking (Exec Mask)](#4-lane-masking-exec-mask)
5. [Datapath Architecture](#5-datapath-architecture)
6. [SIMD Lane Structure](#6-simd-lane-structure)
7. [Parameterized SystemVerilog Design](#7-parameterized-systemverilog-design)
8. [Pipelining](#8-pipelining)
9. [Core Modules](#9-core-modules)
10. [Testbench Strategy](#10-testbench-strategy)
11. [Target Metrics](#11-target-metrics)
12. [Build & Simulate](#12-build--simulate)
13. [Project Roadmap](#13-project-roadmap)

---

## 1. What Is a GPU SIMD ALU?

### Background: CPU vs GPU Execution

A CPU executes instructions on **one or a few** data elements at a time (scalar or narrow SIMD like SSE/AVX). A GPU executes the **same instruction** on **many** data elements simultaneously — this is the SIMD model.

### AMD Radeon Architecture (GCN/RDNA)

In AMD's GPU architecture:

- A **Compute Unit (CU)** is the fundamental processing block
- Each CU contains multiple **SIMD units** (4 in GCN, 2 in RDNA)
- Each SIMD unit operates on a **wavefront** (AMD's term for a group of threads executing in lockstep)
  - GCN wavefront = **64 threads** (64 lanes)
  - RDNA wave32 = **32 threads** (32 lanes), wave64 also supported
- All lanes in a wavefront execute the **same instruction** at the **same time**
- Each lane has its own **ALU** and accesses its own **register data**

### What We're Building

```
                     ┌─────────────────────────────────────────────┐
  Instruction ──────►│              SIMD Vector ALU                │
                     │                                             │
                     │  ┌───────┐ ┌───────┐ ┌───────┐  ┌───────┐  │
  Vector Src A ─────►│  │Lane 0 │ │Lane 1 │ │Lane 2 │..│Lane N │  │
  Vector Src B ─────►│  │  ALU  │ │  ALU  │ │  ALU  │..│  ALU  │  │
                     │  └───┬───┘ └───┬───┘ └───┬───┘  └───┬───┘  │
                     │      │         │         │           │      │
  Exec Mask ────────►│  ┌───▼─────────▼─────────▼───────────▼───┐  │
                     │  │         Result Vector                  │  │
                     │  └────────────────────────────────────────┘  │
                     └─────────────────────────────────────────────┘
```

We are building an **8-lane, 32-bit** SIMD vector ALU — a scaled-down model of what sits inside one AMD CU. This gives us 8 operations per cycle (8 lanes × 1 op/lane/cycle = 8 ops/cycle throughput).

### Key Concepts

| Concept                  | AMD Term                                 | Our Implementation     |
| ------------------------ | ---------------------------------------- | ---------------------- |
| Thread group             | Wavefront (wave64/wave32)                | 8-wide vector          |
| Per-thread ALU           | SIMD Lane                                | `alu_lane` module      |
| Thread mask              | EXEC mask                                | `lane_mask_unit`       |
| Thread-private registers | VGPRs (Vector General Purpose Registers) | `vector_register_file` |
| Instruction dispatch     | Instruction scheduler                    | `instruction_decoder`  |

---

## 2. Instruction Set Architecture

We define a simple but representative ALU instruction set modeled after AMD's Vector ALU (VALU) instructions.

### Instruction Encoding (32-bit)

```
 31    27 26   22 21   17 16   12 11          0
┌────────┬───────┬───────┬───────┬─────────────┐
│ opcode │ vdst  │ vsrc1 │ vsrc0 │  immediate  │
│ [4:0]  │ [4:0] │ [4:0] │ [4:0] │   [11:0]    │
└────────┴───────┴───────┴───────┴─────────────┘
```

- **opcode** (5 bits): Operation to perform (up to 32 operations)
- **vdst** (5 bits): Destination vector register index (0–31)
- **vsrc1** (5 bits): Source 1 vector register index
- **vsrc0** (5 bits): Source 0 vector register index
- **immediate** (12 bits): Immediate value / flags (sign-extended for ALU ops)

### Supported Operations

| Opcode | Mnemonic  | Operation                      | Description            |
| ------ | --------- | ------------------------------ | ---------------------- |
| 5'h00  | V_ADD     | vdst = vsrc0 + vsrc1           | Integer add            |
| 5'h01  | V_SUB     | vdst = vsrc0 - vsrc1           | Integer subtract       |
| 5'h02  | V_MUL_LO  | vdst = (vsrc0 \* vsrc1)[31:0]  | Multiply low 32 bits   |
| 5'h03  | V_MUL_HI  | vdst = (vsrc0 \* vsrc1)[63:32] | Multiply high 32 bits  |
| 5'h04  | V_AND     | vdst = vsrc0 & vsrc1           | Bitwise AND            |
| 5'h05  | V_OR      | vdst = vsrc0 \| vsrc1          | Bitwise OR             |
| 5'h06  | V_XOR     | vdst = vsrc0 ^ vsrc1           | Bitwise XOR            |
| 5'h07  | V_NOT     | vdst = ~vsrc0                  | Bitwise NOT            |
| 5'h08  | V_SHL     | vdst = vsrc0 << vsrc1[4:0]     | Shift left             |
| 5'h09  | V_SHR     | vdst = vsrc0 >> vsrc1[4:0]     | Logical shift right    |
| 5'h0A  | V_SRA     | vdst = vsrc0 >>> vsrc1[4:0]    | Arithmetic shift right |
| 5'h0B  | V_MIN     | vdst = min(vsrc0, vsrc1)       | Signed minimum         |
| 5'h0C  | V_MAX     | vdst = max(vsrc0, vsrc1)       | Signed maximum         |
| 5'h0D  | V_ABS     | vdst = abs(vsrc0)              | Absolute value         |
| 5'h0E  | V_MOV     | vdst = vsrc0                   | Move (copy)            |
| 5'h0F  | V_CMP_EQ  | exec_mask update               | Compare equal          |
| 5'h10  | V_CMP_GT  | exec_mask update               | Compare greater than   |
| 5'h11  | V_CMP_LT  | exec_mask update               | Compare less than      |
| 5'h12  | V_MOV_IMM | vdst = sign_ext(imm)           | Move immediate         |
| 5'h13  | V_ADD_IMM | vdst = vsrc0 + sign_ext(imm)   | Add immediate          |
| 5'h14  | V_NOP     | —                              | No operation           |

### Why These Instructions?

- **Arithmetic (ADD, SUB, MUL)**: Core compute operations — every GPU ALU needs these
- **Bitwise (AND, OR, XOR, NOT)**: Masking, flags, bit manipulation
- **Shift (SHL, SHR, SRA)**: Address computation, fixed-point math
- **Compare (CMP_EQ, CMP_GT, CMP_LT)**: These update the **exec mask** — the GPU equivalent of branching. Instead of an if/else, the GPU masks lanes on/off
- **Immediate ops**: Load constants without needing a separate load unit

---

## 3. Vector Register File

### What Are VGPRs?

In AMD GPUs, **Vector General Purpose Registers (VGPRs)** are the per-lane private registers. Each "register" is actually a vector — one 32-bit value per lane.

```
        Lane 0     Lane 1     Lane 2     Lane 3     Lane 4     Lane 5     Lane 6     Lane 7
v0    [ 0x0001 ] [ 0x0002 ] [ 0x0003 ] [ 0x0004 ] [ 0x0005 ] [ 0x0006 ] [ 0x0007 ] [ 0x0008 ]
v1    [ 0x000A ] [ 0x000B ] [ 0x000C ] [ 0x000D ] [ 0x000E ] [ 0x000F ] [ 0x0010 ] [ 0x0011 ]
v2    [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ]
...
v31   [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ] [  ....  ]
```

### Our Register File Design

| Parameter     | Value                          | Notes                              |
| ------------- | ------------------------------ | ---------------------------------- |
| NUM_REGS      | 32                             | 5-bit address space                |
| DATA_WIDTH    | 32                             | 32-bit per lane                    |
| NUM_LANES     | 8                              | 8 lanes wide                       |
| Read ports    | 2                              | Two source operands (vsrc0, vsrc1) |
| Write ports   | 1                              | One destination (vdst)             |
| Total storage | 32 × 8 × 32 = 8192 bits = 1 KB | Fits in FPGA block RAM             |

### Read/Write Behavior

- **2 reads + 1 write per cycle** (standard 2R1W register file)
- Writes are **gated by the exec mask** — only lanes with mask=1 are updated
- On AMD hardware this is distributed (each lane has its own register slice); we model it as a unified array for simplicity

---

## 4. Lane Masking (Exec Mask)

### The GPU Branch Problem

GPUs don't have traditional branch prediction. Instead, when code has an `if/else`:

```c
// GPU "kernel" running on all 8 lanes
if (thread_id > 3) {
    result = a + b;    // Only lanes 4,5,6,7 execute this
} else {
    result = a - b;    // Only lanes 0,1,2,3 execute this
}
```

The GPU handles this by:

1. **Evaluating the condition** on all lanes → produces a mask
2. **Setting the EXEC mask** to enable only the "true" lanes
3. Executing the `if` body
4. **Inverting the mask** for the `else` body
5. Executing the `else` body
6. **Restoring the full mask**

### EXEC Mask in Our Design

```
exec_mask = 8'b11110000  means lanes 7,6,5,4 are active; lanes 3,2,1,0 are masked off

Instruction: V_ADD v2, v0, v1

Lane 0 (masked): v2[0] unchanged
Lane 1 (masked): v2[1] unchanged
Lane 2 (masked): v2[2] unchanged
Lane 3 (masked): v2[3] unchanged
Lane 4 (active): v2[4] = v0[4] + v1[4]  ← executed
Lane 5 (active): v2[5] = v0[5] + v1[5]  ← executed
Lane 6 (active): v2[6] = v0[6] + v1[6]  ← executed
Lane 7 (active): v2[7] = v0[7] + v1[7]  ← executed
```

### Mask Operations

| Operation         | Description                                                                |
| ----------------- | -------------------------------------------------------------------------- |
| V*CMP*\*          | Comparison instructions set exec_mask based on per-lane compare results    |
| Mask save/restore | Push/pop mask for nested control flow (stored in a mask stack or register) |
| Full mask         | All 1s — all lanes active (default state)                                  |

---

## 5. Datapath Architecture

### High-Level Pipeline

```
┌──────────┐   ┌──────────┐   ┌──────────┐   ┌──────────┐
│  FETCH   │──►│  DECODE  │──►│ EXECUTE  │──►│WRITEBACK │
│          │   │          │   │          │   │          │
│ Read     │   │ Decode   │   │ 8 ALU    │   │ Write    │
│ instruc- │   │ opcode,  │   │ lanes    │   │ results  │
│ tion     │   │ regs,    │   │ compute  │   │ to VRF   │
│          │   │ read VRF │   │ in       │   │ (masked) │
│          │   │          │   │ parallel │   │          │
└──────────┘   └──────────┘   └──────────┘   └──────────┘
     │              │               │               │
     ▼              ▼               ▼               ▼
 Instruction   Decode fields    ALU results     VRF update
 memory/input  Read 2 vectors   8 × 32-bit     Only where
               from VRF        results          exec_mask=1
```

### Data Flow Detail

```
                instruction [31:0]
                         │
                   ┌─────▼─────┐
                   │INSTRUCTION│
                   │ DECODER   │
                   └─────┬─────┘
                         │
            ┌────────────┼─────────────┐
            │            │             │
      ┌─────▼────┐  ┌────▼────┐  ┌─────▼─────┐
      │ opcode   │  │ reg     │  │ immediate │
      │ [4:0]    │  │ addrs   │  │ [11:0]    │
      └─────┬────┘  └────┬────┘  └─────┬─────┘
            │            │             │
            │       ┌─────▼────┐       │
            │       │  VECTOR  │       │
            │       │ REGISTER │       │
            │       │   FILE   │       │
            │       └──┬────┬──┘       │
            │     srcA │    │ srcB     │
            │    [8×32]│    │[8×32]    │
            │          │    │          │
    ┌───────▼──────────▼────▼──────────▼──────┐
    │            SIMD ALU (8 lanes)           │
    │                                         │
    │  ┌──────┐┌──────┐┌──────┐    ┌──────┐   │
    │  │Lane 0││Lane 1││Lane 2│....│Lane 7│   │
    │  └──┬───┘└──┬───┘└──┬───┘    └──┬───┘   │
    │     │       │       │           │       │
    └─────┼───────┼───────┼───────────┼───────┘
          │       │       │           │
    ┌─────▼───────▼───────▼───────────▼────────┐
    │           LANE MASK UNIT                 │
    │     exec_mask gates write-back           │
    └─────────────────┬────────────────────────┘
                      │
                ┌─────▼─────┐
                │ WRITEBACK │
                │ to VRF    │
                └───────────┘
```

---

## 6. SIMD Lane Structure

### What Is a Lane?

Each **lane** is an independent ALU that processes one element of the vector. All lanes receive the **same opcode** but operate on **different data** (their own slice of the vector registers).

### Single Lane Internals

```
         ┌──────────────────────────┐
         │       ALU Lane i         │
         │                          │
 src_a ──►  ┌────────────────────┐  │
 [31:0]  │  │                    │  │
         │  │   Arithmetic Unit  │  │──► result [31:0]
 src_b ──►  │   (add/sub/mul/    │  │
 [31:0]  │  │    shift/logic/    │  │──► cmp_flag (1-bit)
         │  │    compare)        │  │
 opcode ─►  │                    │  │
 [4:0]   │  └────────────────────┘  │
         │                          │
 imm ────►                          │
 [11:0]  │                          │
         └──────────────────────────┘
```

### Lane Operations

Each lane independently computes based on `opcode`:

- **ADD/SUB**: Standard 32-bit integer add/subtract
- **MUL_LO/MUL_HI**: 32×32 → 64-bit multiply, select low or high half (uses DSP slices on FPGA)
- **Logic**: AND, OR, XOR, NOT — pure combinational
- **Shift**: Barrel shifter (left, logical right, arithmetic right)
- **Compare**: Produces a 1-bit flag that feeds into the lane mask unit

---

## 7. Parameterized SystemVerilog Design

### Key Parameters

All modules use a shared parameter package so you can scale the design:

```systemverilog
// In simd_defs.sv
parameter NUM_LANES   = 8;     // Number of SIMD lanes (AMD: 16, 32, or 64)
parameter DATA_WIDTH  = 32;    // Bits per lane
parameter NUM_REGS    = 32;    // Vector registers
parameter OPCODE_W    = 5;     // Opcode width
parameter REG_ADDR_W  = 5;     // Register address width
parameter IMM_W       = 12;    // Immediate width
parameter INSTR_W     = 32;    // Total instruction width
```

### Why Parameterize?

- **Scalability**: Change `NUM_LANES` from 8 to 16 or 32 to model wider wavefronts
- **Portability**: Adjust `DATA_WIDTH` for 16-bit (half precision) experiments
- **FPGA fitting**: Reduce `NUM_REGS` if you run out of block RAM

---

## 8. Pipelining

### Pipeline Stages

Our design uses a **3-stage pipeline** (optionally 4 with a dedicated fetch stage):

| Stage | Name               | Action                                          |
| ----- | ------------------ | ----------------------------------------------- |
| 1     | **Decode (ID)**    | Decode instruction, read operands from VRF      |
| 2     | **Execute (EX)**   | All 8 ALU lanes compute in parallel             |
| 3     | **Writeback (WB)** | Write results back to VRF (masked by exec_mask) |

### Pipeline Timing

```
Cycle:    1       2       3       4       5       6
        ┌──────┐──────┐──────┐
Instr 0 │  ID  │  EX  │  WB  │
        └──────┘──────┘──────┘
                ┌──────┐──────┐──────┐
Instr 1         │  ID  │  EX  │  WB  │
                └──────┘──────┘──────┘
                        ┌──────┐──────┐──────┐
Instr 2                 │  ID  │  EX  │  WB  │
                        └──────┘──────┘──────┘
```

- **Throughput**: 1 instruction per cycle (after pipeline fills) → 8 ops/cycle
- **Latency**: 3 cycles per instruction

### Hazard Handling

| Hazard                     | Solution                                                  |
| -------------------------- | --------------------------------------------------------- |
| **RAW** (read-after-write) | Result forwarding from WB → ID, or pipeline stall         |
| **Structural**             | Single-issue, so no resource conflicts                    |
| **Control**                | EXEC mask changes take effect next cycle (1-cycle bubble) |

For a first implementation, a simple **stall on hazard** approach is fine. Forwarding can be added as an optimization.

---

## 9. Core Modules

### Module Hierarchy

```
simd_core (TOP)
├── instruction_decoder
├── vector_register_file
├── simd_alu
│   ├── alu_lane [0]
│   ├── alu_lane [1]
│   ├── ...
│   └── alu_lane [NUM_LANES-1]
├── lane_mask_unit
└── pipeline_control (optional)
```

### Module Descriptions

| Module                 | File                          | Purpose                                                               |
| ---------------------- | ----------------------------- | --------------------------------------------------------------------- |
| `simd_core`            | `rtl/simd_core.sv`            | Top-level: connects all modules, manages pipeline registers           |
| `instruction_decoder`  | `rtl/instruction_decoder.sv`  | Decodes 32-bit instruction into opcode, register addresses, immediate |
| `vector_register_file` | `rtl/vector_register_file.sv` | 2R1W register file, 32 regs × 8 lanes × 32 bits                       |
| `simd_alu`             | `rtl/simd_alu.sv`             | Instantiates NUM_LANES `alu_lane` modules, fans out data              |
| `alu_lane`             | `rtl/alu_lane.sv`             | Single 32-bit ALU: add, sub, mul, shift, logic, compare               |
| `lane_mask_unit`       | `rtl/lane_mask_unit.sv`       | Manages EXEC mask: set from compares, save/restore                    |
| `pipeline_control`     | `rtl/pipeline_control.sv`     | Stall logic, hazard detection, valid bits                             |

### Suggested Build Order

1. **`alu_lane`** — Start here. A single ALU is self-contained and easy to test.
2. **`instruction_decoder`** — Pure combinational, easy to verify.
3. **`vector_register_file`** — Register file with masked writes.
4. **`lane_mask_unit`** — Exec mask logic.
5. **`simd_alu`** — Wire up 8 lanes.
6. **`pipeline_control`** — Add pipeline registers and stall logic.
7. **`simd_core`** — Integrate everything.
8. **Testbench** — Load vectors, issue instructions, verify results.

---

## 10. Testbench Strategy

### Test Phases

1. **Unit tests**: Test each module independently
   - `alu_lane`: Feed all opcodes, check results
   - `vector_register_file`: Write vectors, read back, verify masked writes
   - `lane_mask_unit`: Set/clear/save/restore masks

2. **Integration test**: `simd_core` testbench
   - Load vector registers with known data
   - Issue a sequence of instructions
   - Check output register contents

### Example Test Sequence

```
// Load v0 = [1, 2, 3, 4, 5, 6, 7, 8]  (one value per lane)
// Load v1 = [10, 20, 30, 40, 50, 60, 70, 80]
// Issue: V_ADD v2, v0, v1
// Expect: v2 = [11, 22, 33, 44, 55, 66, 77, 88]

// Set exec_mask = 8'b11110000
// Issue: V_SUB v3, v1, v0
// Expect: v3[7:4] = [72, 54, 47, 36]  (active lanes)
// Expect: v3[3:0] = unchanged          (masked lanes)
```

### Self-Checking Testbench

The testbench should:

- Automatically compare expected vs actual results
- Print PASS/FAIL for each test
- Use `$display` / `$error` for logging
- Generate a VCD waveform for GTKWave inspection

---

## 11. Target Metrics

| Metric         | Target      | How to Achieve                                                    |
| -------------- | ----------- | ----------------------------------------------------------------- |
| **Fmax**       | ≥ 150 MHz   | Pipeline registers between stages; keep combinational paths short |
| **LUT usage**  | ≤ 3000      | 8 lanes × ~300 LUTs/lane is in budget; avoid unnecessary muxing   |
| **DSP usage**  | ≤ 8         | One DSP48 per lane for multiply; 8 lanes = 8 DSPs                 |
| **Throughput** | 8 ops/cycle | 8 lanes × 1 instruction/cycle = 8 operations per cycle            |

### FPGA Resource Notes

- **DSP48 slices**: Each handles one 32×32 multiply. Map `V_MUL_LO`/`V_MUL_HI` to DSP inference with `(* use_dsp = "yes" *)` attribute
- **Block RAM**: The 1 KB register file fits in 1–2 BRAMs, or can use distributed RAM (LUTs)
- **Timing**: The multiply is the critical path. Pipelining the multiply (split across EX stages) helps if Fmax is tight

---

## 12. Build & Simulate

### Using Icarus Verilog + GTKWave (Free)

```bash
# Compile all RTL + testbench
iverilog -g2012 -o simd_sim \
    rtl/simd_defs.sv \
    rtl/alu_lane.sv \
    rtl/instruction_decoder.sv \
    rtl/vector_register_file.sv \
    rtl/lane_mask_unit.sv \
    rtl/simd_alu.sv \
    rtl/pipeline_control.sv \
    rtl/simd_core.sv \
    tb/simd_core_tb.sv

# Run simulation
vvp simd_sim

# View waveforms
gtkwave simd_core.vcd
```

### Using Verilator (Faster, lint checking)

```bash
# Lint check (catches common mistakes)
verilator --lint-only -Wall rtl/*.sv

# Full simulation (requires C++ wrapper)
verilator --cc --exe --build -j 0 \
    rtl/simd_core.sv tb/sim_main.cpp
```

### Synthesis (Xilinx Vivado)

```tcl
# In Vivado TCL console
read_verilog -sv [glob rtl/*.sv]
synth_design -top simd_core -part xc7a35tcpg236-1
report_utilization
report_timing_summary
```

---

## 13. Project Roadmap

### Phase 1: Foundation (Start Here)

- [ ] Implement `alu_lane.sv` — get a single lane working with all opcodes
- [ ] Write a unit testbench for `alu_lane`
- [ ] Implement `instruction_decoder.sv`

### Phase 2: Vector Infrastructure

- [ ] Implement `vector_register_file.sv` with masked writes
- [ ] Implement `lane_mask_unit.sv`
- [ ] Unit test both modules

### Phase 3: SIMD Integration

- [ ] Implement `simd_alu.sv` (instantiate 8 lanes)
- [ ] Implement `simd_core.sv` (wire everything together, add pipeline regs)
- [ ] Implement `pipeline_control.sv` for hazard detection

### Phase 4: Verification

- [ ] Write comprehensive `simd_core_tb.sv`
- [ ] Test all opcodes
- [ ] Test exec mask behavior (compare → mask → execute → restore)
- [ ] Test pipeline behavior (back-to-back instructions, hazards)

### Phase 5: Optimization

- [ ] Synthesize and check timing/area
- [ ] Add result forwarding if needed for Fmax
- [ ] Tune DSP inference for multiplies
- [ ] Iterate until metrics are met

---

## File Structure

```
SIMD_ALU/
├── README.md                    ← You are here
├── rtl/
│   ├── simd_defs.sv             ← Shared parameters and types
│   ├── alu_lane.sv              ← Single ALU lane
│   ├── instruction_decoder.sv   ← Instruction decoder
│   ├── vector_register_file.sv  ← 2R1W vector register file
│   ├── lane_mask_unit.sv        ← EXEC mask management
│   ├── simd_alu.sv              ← 8-lane SIMD ALU wrapper
│   ├── pipeline_control.sv      ← Hazard detection & stalls
│   └── simd_core.sv             ← Top-level module
└── tb/
    └── simd_core_tb.sv          ← Integration testbench
```

---

## References

- [AMD GCN Architecture Whitepaper](https://www.amd.com/system/files/documents/GCN_Architecture_whitepaper.pdf)
- [AMD RDNA Architecture Overview](https://www.amd.com/en/technologies/rdna)
- [AMD ISA Documentation (GCN3)](https://developer.amd.com/wp-content/resources/Vega_Shader_ISA_28July2017.pdf)
- Hennessy & Patterson, _Computer Architecture: A Quantitative Approach_ — Chapter on Data-Level Parallelism

Created with the assistance of Claude Opus 4.6 by Anthropic.
