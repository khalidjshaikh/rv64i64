//
// Immediate generator.
//
// Produces the sign-extended 64-bit immediate for every RV64I instruction
// format.  Shift-immediate instructions get their shift amount (6 bits for
// 64-bit shifts, 5 bits for *W shifts) zero-extended instead, because those
// bits are not a signed immediate.
//
`timescale 1ns / 1ps

`include "defs.vh"

module immgen (
    input  wire [31:0] instr,
    output reg  [63:0] imm
);

    wire [6:0] opc = instr[6:0];
    wire [2:0] f3  = instr[14:12];

    always @* begin
        case (opc)
            `OPC_LUI, `OPC_AUIPC:
                imm = {{32{instr[31]}}, instr[31:12], 12'd0};

            `OPC_JAL:
                imm = {{44{instr[31]}}, instr[19:12], instr[20],
                       instr[30:21], 1'b0};

            `OPC_BRANCH:
                imm = {{52{instr[31]}}, instr[7], instr[30:25],
                       instr[11:8], 1'b0};

            `OPC_LOAD, `OPC_JALR:
                imm = {{52{instr[31]}}, instr[31:20]};

            `OPC_STORE:
                imm = {{52{instr[31]}}, instr[31:25], instr[11:7]};

            `OPC_OP_IMM:
                imm = (f3 == 3'b001 || f3 == 3'b101)
                        ? {58'd0, instr[25:20]}
                        : {{52{instr[31]}}, instr[31:20]};

            `OPC_OP_IMM_32:
                imm = (f3 == 3'b001 || f3 == 3'b101)
                        ? {59'd0, instr[24:20]}
                        : {{52{instr[31]}}, instr[31:20]};

            default:
                imm = 64'd0;
        endcase
    end

endmodule
