//
// Control decoder for RV64I.
//
// Pure combinational logic: instruction bits in, control signals out.  All
// state lives in the pipeline registers inside core.v.
//
`timescale 1ns / 1ps

`include "defs.vh"

module decoder (
    input  wire [31:0] instr,

    output reg         reg_we,
    output reg  [1:0]  wb_sel,
    output reg  [3:0]  alu_op,
    output reg  [1:0]  alu_a_sel,
    output reg         alu_b_sel,
    output reg         mem_read,
    output reg         mem_write,
    output reg  [1:0]  mem_size,
    output reg         mem_unsigned,
    output reg         branch,
    output reg         jump,
    output reg         jalr,
    output reg         sys,
    output reg  [2:0]  branch_f3,
    output reg  [4:0]  rd,
    output reg  [4:0]  rs1,
    output reg  [4:0]  rs2
);

    wire [6:0] opc = instr[6:0];
    wire [2:0] f3  = instr[14:12];
    wire       b30 = instr[30];

    always @* begin
        // Defaults: an unrecognised word is a harmless no-op.
        reg_we       = 1'b0;
        wb_sel       = `WB_ALU;
        alu_op       = `ALU_ADD;
        alu_a_sel    = `A_RS1;
        alu_b_sel    = `B_IMM;
        mem_read     = 1'b0;
        mem_write    = 1'b0;
        mem_size     = `SZ_D;
        mem_unsigned = 1'b0;
        branch       = 1'b0;
        jump         = 1'b0;
        jalr         = 1'b0;
        sys          = 1'b0;
        branch_f3    = f3;
        rd           = instr[11:7];
        rs1          = instr[19:15];
        rs2          = instr[24:20];

        case (opc)
            `OPC_LUI: begin
                reg_we   = 1'b1;
                alu_op   = `ALU_PASS_B;
            end

            `OPC_AUIPC: begin
                reg_we    = 1'b1;
                alu_op    = `ALU_ADD;
                alu_a_sel = `A_PC;
            end

            `OPC_JAL: begin
                reg_we    = 1'b1;
                wb_sel    = `WB_PC4;
                jump      = 1'b1;
                alu_a_sel = `A_ZERO;
            end

            `OPC_JALR: begin
                reg_we = 1'b1;
                wb_sel = `WB_PC4;
                jump   = 1'b1;
                jalr   = 1'b1;
            end

            `OPC_BRANCH: begin
                branch    = 1'b1;
                alu_b_sel = `B_RS2;
            end

            `OPC_LOAD: begin
                reg_we   = 1'b1;
                wb_sel   = `WB_MEM;
                mem_read = 1'b1;
                case (f3)
                    3'b000: begin mem_size = `SZ_B; mem_unsigned = 1'b0; end
                    3'b001: begin mem_size = `SZ_H; mem_unsigned = 1'b0; end
                    3'b010: begin mem_size = `SZ_W; mem_unsigned = 1'b0; end
                    3'b011: begin mem_size = `SZ_D; mem_unsigned = 1'b0; end
                    3'b100: begin mem_size = `SZ_B; mem_unsigned = 1'b1; end
                    3'b101: begin mem_size = `SZ_H; mem_unsigned = 1'b1; end
                    3'b110: begin mem_size = `SZ_W; mem_unsigned = 1'b1; end
                    default: begin reg_we = 1'b0; mem_read = 1'b0; end
                endcase
            end

            `OPC_STORE: begin
                mem_write = 1'b1;
                case (f3)
                    3'b000: mem_size = `SZ_B;
                    3'b001: mem_size = `SZ_H;
                    3'b010: mem_size = `SZ_W;
                    3'b011: mem_size = `SZ_D;
                    default: mem_write = 1'b0;
                endcase
            end

            `OPC_OP_IMM: begin
                reg_we = 1'b1;
                case (f3)
                    3'b000: alu_op = `ALU_ADD;
                    3'b001: alu_op = `ALU_SLL;
                    3'b010: alu_op = `ALU_SLT;
                    3'b011: alu_op = `ALU_SLTU;
                    3'b100: alu_op = `ALU_XOR;
                    3'b101: alu_op = b30 ? `ALU_SRA : `ALU_SRL;
                    3'b110: alu_op = `ALU_OR;
                    3'b111: alu_op = `ALU_AND;
                endcase
            end

            `OPC_OP: begin
                reg_we    = 1'b1;
                alu_b_sel = `B_RS2;
                case (f3)
                    3'b000: alu_op = b30 ? `ALU_SUB  : `ALU_ADD;
                    3'b001: alu_op = `ALU_SLL;
                    3'b010: alu_op = `ALU_SLT;
                    3'b011: alu_op = `ALU_SLTU;
                    3'b100: alu_op = `ALU_XOR;
                    3'b101: alu_op = b30 ? `ALU_SRA  : `ALU_SRL;
                    3'b110: alu_op = `ALU_OR;
                    3'b111: alu_op = `ALU_AND;
                endcase
            end

            `OPC_OP_IMM_32: begin
                reg_we = 1'b1;
                case (f3)
                    3'b000: alu_op = `ALU_ADDW;
                    3'b001: alu_op = `ALU_SLLW;
                    3'b101: alu_op = b30 ? `ALU_SRAW : `ALU_SRLW;
                    default: reg_we = 1'b0;
                endcase
            end

            `OPC_OP_32: begin
                reg_we    = 1'b1;
                alu_b_sel = `B_RS2;
                case (f3)
                    3'b000: alu_op = b30 ? `ALU_SUBW : `ALU_ADDW;
                    3'b001: alu_op = `ALU_SLLW;
                    3'b101: alu_op = b30 ? `ALU_SRAW : `ALU_SRLW;
                    default: reg_we = 1'b0;
                endcase
            end

            `OPC_FENCE: begin
                // The core is in-order and the memory model is single-cycle,
                // so fences retire as no-ops.
            end

            `OPC_SYSTEM: begin
                // ECALL / EBREAK both stop the simulation (funct3 == 0).
                if (f3 == 3'b000)
                    sys = 1'b1;
            end

            default: begin
                // Illegal / zero word: decode as a no-op.
            end
        endcase
    end

endmodule
