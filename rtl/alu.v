//
// 64-bit integer ALU for RV64I.
//
// All RV64I register-register and register-immediate operations, including
// the *W (32-bit) forms, are folded into this one combinational unit.  The
// *W forms operate on the low 32 bits and sign-extend the result back to 64
// bits, exactly as the ISA requires.
//
`timescale 1ns / 1ps

`include "defs.vh"

module alu (
    input  wire [3:0]  op,
    input  wire [63:0] a,
    input  wire [63:0] b,
    output reg  [63:0] y
);

    wire [31:0] a32 = a[31:0];
    wire [31:0] b32 = b[31:0];

    wire [31:0] addw32 = a32 + b32;
    wire [31:0] subw32 = a32 - b32;
    wire [31:0] sllw32 = a32 << b[4:0];
    wire [31:0] srlw32 = a32 >> b[4:0];
    wire [31:0] sraw32 = $signed(a32) >>> b[4:0];

    always @* begin
        case (op)
            `ALU_ADD:    y = a + b;
            `ALU_SUB:    y = a - b;
            `ALU_SLL:    y = a << b[5:0];
            `ALU_SLT:    y = {{63{1'b0}}, ($signed(a) < $signed(b))};
            `ALU_SLTU:   y = {{63{1'b0}}, (a < b)};
            `ALU_XOR:    y = a ^ b;
            `ALU_SRL:    y = a >> b[5:0];
            `ALU_SRA:    y = $signed(a) >>> b[5:0];
            `ALU_OR:     y = a | b;
            `ALU_AND:    y = a & b;
            `ALU_PASS_B: y = b;
            `ALU_ADDW:   y = {{32{addw32[31]}}, addw32};
            `ALU_SUBW:   y = {{32{subw32[31]}}, subw32};
            `ALU_SLLW:   y = {{32{sllw32[31]}}, sllw32};
            `ALU_SRLW:   y = {{32{srlw32[31]}}, srlw32};
            `ALU_SRAW:   y = {{32{sraw32[31]}}, sraw32};
            default:     y = 64'd0;
        endcase
    end

endmodule
