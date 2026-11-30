//
// Shared definitions for rv64i64 -- a 64-bit RISC-V (RV64I) processor.
//
// Every RTL module includes this file, so the opcode and control encodings
// live in exactly one place.  The Python assembler/emulator carry their own
// copy of the ISA table (sw/isa.py) and cross-check it against this file.
//

`ifndef RV64I_DEFS_VH
`define RV64I_DEFS_VH

// ---------------------------------------------------------------------------
// Instruction opcodes (bits [6:0])
// ---------------------------------------------------------------------------
`define OPC_LUI        7'b0110111
`define OPC_AUIPC      7'b0010111
`define OPC_JAL        7'b1101111
`define OPC_JALR       7'b1100111
`define OPC_BRANCH     7'b1100011
`define OPC_LOAD       7'b0000011
`define OPC_STORE      7'b0100011
`define OPC_OP_IMM     7'b0010011
`define OPC_OP         7'b0110011
`define OPC_OP_IMM_32  7'b0011011
`define OPC_OP_32      7'b0111011
`define OPC_FENCE      7'b0001111
`define OPC_SYSTEM     7'b1110011

// ---------------------------------------------------------------------------
// ALU operations
// ---------------------------------------------------------------------------
`define ALU_ADD        4'd0
`define ALU_SUB        4'd1
`define ALU_SLL        4'd2
`define ALU_SLT        4'd3
`define ALU_SLTU       4'd4
`define ALU_XOR        4'd5
`define ALU_SRL        4'd6
`define ALU_SRA        4'd7
`define ALU_OR         4'd8
`define ALU_AND        4'd9
`define ALU_PASS_B     4'd10   // LUI: result is the immediate
`define ALU_ADDW       4'd11
`define ALU_SUBW       4'd12
`define ALU_SLLW       4'd13
`define ALU_SRLW       4'd14
`define ALU_SRAW       4'd15

// ---------------------------------------------------------------------------
// Write-back source
// ---------------------------------------------------------------------------
`define WB_ALU         2'd0
`define WB_MEM         2'd1
`define WB_PC4         2'd2   // link register for JAL/JALR

// ---------------------------------------------------------------------------
// ALU operand-A source
// ---------------------------------------------------------------------------
`define A_RS1          2'd0
`define A_PC           2'd1
`define A_ZERO         2'd2

// ALU operand-B source
`define B_RS2          1'b0
`define B_IMM          1'b1

// ---------------------------------------------------------------------------
// Memory access size
// ---------------------------------------------------------------------------
`define SZ_B           2'd0
`define SZ_H           2'd1
`define SZ_W           2'd2
`define SZ_D           2'd3

// The memory model is byte addressable.  The size of the address space is a
// compile-time quantity so the synthesised RAM can be made small; the default
// is 16 KiB which is plenty for the example programs.  MEM_BYTES must be a
// power of two.
`ifndef MEM_BYTES
`define MEM_BYTES 16384
`endif

// Address of the memory-mapped output register.  A store here is written to
// the host console instead of RAM (0xFFFF_FFFF_FFFF_FFF0 == -16).
`define IO_ADDR 64'hFFFF_FFFF_FFFF_FFF0

`endif // RV64I_DEFS_VH
