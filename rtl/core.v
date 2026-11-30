//
// rv64i core -- a classic five-stage in-order pipeline.
//
//   IF  instruction fetch
//   ID  decode, register read, hazard detection
//   EX  ALU, branch/jump resolution, operand forwarding
//   MEM data memory / memory-mapped I/O
//   WB  register write-back
//
// Hazards:
//   * full forwarding EX/MEM -> EX and MEM/WB -> EX (and WB -> ID via the
//     register file's write-through bypass),
//   * one-cycle stall on a load immediately followed by a consumer
//     (load-use hazard),
//   * branch/jump/ECALL are resolved in EX, which flushes the two younger
//     instructions (IF/ID and ID/EX).
//
`timescale 1ns / 1ps

`include "defs.vh"

module core (
    input  wire        clk,
    input  wire        rst,

    // instruction port (combinational read)
    output wire [63:0] imem_addr,
    input  wire [31:0] imem_rdata,

    // data port
    output wire [63:0] dmem_addr,
    output wire [63:0] dmem_wdata,
    output wire        dmem_we,
    output wire [1:0]  dmem_size,
    output wire        dmem_unsigned,
    input  wire [63:0] dmem_rdata,

    // memory-mapped output
    output wire        io_we,
    output wire [63:0] io_wdata,

    // asserted for one cycle when ECALL/EBREAK reaches write-back
    output wire        halt
);

    // -----------------------------------------------------------------------
    // Stage 1: IF
    // -----------------------------------------------------------------------
    reg [63:0] pc;

    assign imem_addr = pc;

    // IF/ID pipeline register
    reg [63:0] if_pc;
    reg [31:0] if_instr;
    reg        if_valid;

    // EX/MEM pipeline register
    reg [63:0] exmem_alu;
    reg [63:0] exmem_rs2;
    reg [63:0] exmem_pc4;
    reg [4:0]  exmem_rd;
    reg [1:0]  exmem_wb_sel;
    reg [1:0]  exmem_mem_size;
    reg        exmem_reg_we;
    reg        exmem_mem_read;
    reg        exmem_mem_write;
    reg        exmem_mem_unsigned;
    reg        exmem_sys;
    reg        exmem_valid;

    // MEM/WB pipeline register
    reg [63:0] memwb_data;
    reg [4:0]  memwb_rd;
    reg        memwb_reg_we;
    reg        memwb_sys;
    reg        memwb_valid;

    // -----------------------------------------------------------------------
    // Stage 2: ID
    // -----------------------------------------------------------------------
    wire [4:0] dec_rd, dec_rs1, dec_rs2;
    wire [63:0] id_imm;

    wire        dec_reg_we;
    wire [1:0]  dec_wb_sel;
    wire [3:0]  dec_alu_op;
    wire [1:0]  dec_alu_a_sel;
    wire        dec_alu_b_sel;
    wire        dec_mem_read, dec_mem_write;
    wire [1:0]  dec_mem_size;
    wire        dec_mem_unsigned;
    wire        dec_branch, dec_jump, dec_jalr, dec_sys;
    wire [2:0]  dec_branch_f3;

    decoder u_decoder (
        .instr        (if_instr),
        .reg_we       (dec_reg_we),
        .wb_sel       (dec_wb_sel),
        .alu_op       (dec_alu_op),
        .alu_a_sel    (dec_alu_a_sel),
        .alu_b_sel    (dec_alu_b_sel),
        .mem_read     (dec_mem_read),
        .mem_write    (dec_mem_write),
        .mem_size     (dec_mem_size),
        .mem_unsigned (dec_mem_unsigned),
        .branch       (dec_branch),
        .jump         (dec_jump),
        .jalr         (dec_jalr),
        .sys          (dec_sys),
        .branch_f3    (dec_branch_f3),
        .rd           (dec_rd),
        .rs1          (dec_rs1),
        .rs2          (dec_rs2)
    );

    immgen u_immgen (
        .instr (if_instr),
        .imm   (id_imm)
    );

    // Register file.  Write-back is stage 5; the write-through bypass inside
    // the register file covers the WB -> ID dependency.
    wire [63:0] id_rs1_val, id_rs2_val;

    regfile u_regfile (
        .clk    (clk),
        .rst    (rst),
        .we     (memwb_valid && memwb_reg_we),
        .waddr  (memwb_rd),
        .wdata  (memwb_data),
        .raddr1 (if_instr[19:15]),
        .rdata1 (id_rs1_val),
        .raddr2 (if_instr[24:20]),
        .rdata2 (id_rs2_val)
    );

    // -----------------------------------------------------------------------
    // ID/EX pipeline register
    // -----------------------------------------------------------------------
    reg [63:0] idex_pc;
    reg [63:0] idex_rs1_val;
    reg [63:0] idex_rs2_val;
    reg [63:0] idex_imm;
    reg [4:0]  idex_rs1;
    reg [4:0]  idex_rs2;
    reg [4:0]  idex_rd;
    reg [3:0]  idex_alu_op;
    reg [1:0]  idex_alu_a_sel;
    reg        idex_alu_b_sel;
    reg [1:0]  idex_wb_sel;
    reg [1:0]  idex_mem_size;
    reg        idex_reg_we;
    reg        idex_mem_read;
    reg        idex_mem_write;
    reg        idex_mem_unsigned;
    reg        idex_branch;
    reg        idex_jump;
    reg        idex_jalr;
    reg        idex_sys;
    reg [2:0]  idex_branch_f3;
    reg        idex_valid;

    // -----------------------------------------------------------------------
    // Stage 3: EX
    // -----------------------------------------------------------------------

    // Forwarding selectors.
    // The EX/MEM stage may hold a link value (JAL/JALR) rather than an ALU
    // result, so the forwarded value is taken from the write-back mux.
    wire [63:0] exmem_fwd = (exmem_wb_sel == `WB_PC4) ? exmem_pc4 : exmem_alu;

    wire can_fwd_exmem = exmem_valid && exmem_reg_we && (exmem_rd != 5'd0)
                         && !exmem_mem_read;
    wire can_fwd_memwb = memwb_valid && memwb_reg_we && (memwb_rd != 5'd0);

    wire sel_ex_rs1 = can_fwd_exmem && (exmem_rd == idex_rs1);
    wire sel_wb_rs1 = can_fwd_memwb && (memwb_rd == idex_rs1);
    wire sel_ex_rs2 = can_fwd_exmem && (exmem_rd == idex_rs2);
    wire sel_wb_rs2 = can_fwd_memwb && (memwb_rd == idex_rs2);

    wire [63:0] ex_rs1 = sel_ex_rs1 ? exmem_fwd :
                         sel_wb_rs1 ? memwb_data : idex_rs1_val;
    wire [63:0] ex_rs2 = sel_ex_rs2 ? exmem_fwd :
                         sel_wb_rs2 ? memwb_data : idex_rs2_val;

    wire [63:0] ex_a = (idex_alu_a_sel == `A_PC)   ? idex_pc :
                       (idex_alu_a_sel == `A_ZERO) ? 64'd0   : ex_rs1;
    wire [63:0] ex_b = idex_alu_b_sel ? idex_imm : ex_rs2;

    wire [63:0] ex_alu_y;

    alu u_alu (
        .op (idex_alu_op),
        .a  (ex_a),
        .b  (ex_b),
        .y  (ex_alu_y)
    );

    // Branch comparison (uses the forwarded operands).
    wire br_eq  = (ex_rs1 == ex_rs2);
    wire br_lt  = ($signed(ex_rs1) < $signed(ex_rs2));
    wire br_ltu = (ex_rs1 < ex_rs2);
    reg  br_cond;

    always @* begin
        case (idex_branch_f3)
            3'b000:  br_cond = br_eq;
            3'b001:  br_cond = !br_eq;
            3'b100:  br_cond = br_lt;
            3'b101:  br_cond = !br_lt;
            3'b110:  br_cond = br_ltu;
            3'b111:  br_cond = !br_ltu;
            default: br_cond = 1'b0;
        endcase
    end

    wire take_branch = idex_valid && idex_branch && br_cond;
    wire do_jump     = idex_valid && idex_jump;
    wire redirect    = take_branch || do_jump;
    wire do_sys      = idex_valid && idex_sys;

    wire [63:0] ex_target = idex_jalr
                            ? ((ex_rs1 + idex_imm) & ~64'd1)
                            : (idex_pc + idex_imm);

    // -----------------------------------------------------------------------
    // Stage 4: MEM
    // -----------------------------------------------------------------------
    wire mem_is_io = (exmem_alu == `IO_ADDR);
    wire mem_we    = exmem_valid && exmem_mem_write;

    assign dmem_addr  = exmem_alu;
    assign dmem_wdata = exmem_rs2;
    assign dmem_we       = mem_we && !mem_is_io;
    assign dmem_size     = exmem_mem_size;
    assign dmem_unsigned = exmem_mem_unsigned;

    assign io_we    = mem_we && mem_is_io;
    assign io_wdata = exmem_rs2;

    wire [63:0] mem_load_data = mem_is_io ? 64'd0 : dmem_rdata;

    // -----------------------------------------------------------------------
    // MEM/WB pipeline register: write-back data mux
    // -----------------------------------------------------------------------

    assign halt = memwb_valid && memwb_sys;

    // -----------------------------------------------------------------------
    // Hazard detection
    // -----------------------------------------------------------------------
    wire load_use = idex_valid && idex_mem_read && (idex_rd != 5'd0)
                    && if_valid
                    && ((idex_rd == if_instr[19:15]) ||
                        (idex_rd == if_instr[24:20]));

    wire stall = load_use && !redirect && !do_sys;

    // -----------------------------------------------------------------------
    // Pipeline registers
    // -----------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            pc              <= 64'd0;
            if_pc           <= 64'd0;
            if_instr        <= 32'd0;
            if_valid        <= 1'b0;

            idex_pc         <= 64'd0;
            idex_rs1_val    <= 64'd0;
            idex_rs2_val    <= 64'd0;
            idex_imm        <= 64'd0;
            idex_rs1        <= 5'd0;
            idex_rs2        <= 5'd0;
            idex_rd         <= 5'd0;
            idex_alu_op     <= `ALU_ADD;
            idex_alu_a_sel  <= `A_RS1;
            idex_alu_b_sel  <= `B_IMM;
            idex_wb_sel     <= `WB_ALU;
            idex_mem_size   <= `SZ_D;
            idex_reg_we     <= 1'b0;
            idex_mem_read   <= 1'b0;
            idex_mem_write  <= 1'b0;
            idex_mem_unsigned <= 1'b0;
            idex_branch     <= 1'b0;
            idex_jump       <= 1'b0;
            idex_jalr       <= 1'b0;
            idex_sys        <= 1'b0;
            idex_branch_f3  <= 3'd0;
            idex_valid      <= 1'b0;

            exmem_alu       <= 64'd0;
            exmem_rs2       <= 64'd0;
            exmem_pc4       <= 64'd0;
            exmem_rd        <= 5'd0;
            exmem_wb_sel    <= `WB_ALU;
            exmem_mem_size  <= `SZ_D;
            exmem_reg_we    <= 1'b0;
            exmem_mem_read  <= 1'b0;
            exmem_mem_write <= 1'b0;
            exmem_mem_unsigned <= 1'b0;
            exmem_sys       <= 1'b0;
            exmem_valid     <= 1'b0;

            memwb_data      <= 64'd0;
            memwb_rd        <= 5'd0;
            memwb_reg_we    <= 1'b0;
            memwb_sys       <= 1'b0;
            memwb_valid     <= 1'b0;
        end else begin
            // ------------------------------ IF
            if (redirect)
                pc <= ex_target;
            else if (do_sys || stall)
                pc <= pc;
            else
                pc <= pc + 64'd4;

            // ------------------------------ IF/ID
            if (redirect || do_sys) begin
                if_valid <= 1'b0;
                if_pc    <= 64'd0;
                if_instr <= 32'd0;
            end else if (stall) begin
                // Hold the instruction in ID (and the PC) for one cycle.
            end else begin
                if_valid <= 1'b1;
                if_pc    <= pc;
                if_instr <= imem_rdata;
            end

            // ------------------------------ ID/EX
            if (redirect || do_sys || stall) begin
                idex_valid      <= 1'b0;
                idex_reg_we     <= 1'b0;
                idex_mem_read   <= 1'b0;
                idex_mem_write  <= 1'b0;
                idex_branch     <= 1'b0;
                idex_jump       <= 1'b0;
                idex_jalr       <= 1'b0;
                idex_sys        <= 1'b0;
                idex_rd         <= 5'd0;
                idex_rs1        <= 5'd0;
                idex_rs2        <= 5'd0;
            end else begin
                idex_pc         <= if_pc;
                idex_rs1_val    <= id_rs1_val;
                idex_rs2_val    <= id_rs2_val;
                idex_imm        <= id_imm;
                idex_rs1        <= dec_rs1;
                idex_rs2        <= dec_rs2;
                idex_rd         <= dec_rd;
                idex_alu_op     <= dec_alu_op;
                idex_alu_a_sel  <= dec_alu_a_sel;
                idex_alu_b_sel  <= dec_alu_b_sel;
                idex_wb_sel     <= dec_wb_sel;
                idex_mem_size   <= dec_mem_size;
                idex_reg_we     <= dec_reg_we;
                idex_mem_read   <= dec_mem_read;
                idex_mem_write  <= dec_mem_write;
                idex_mem_unsigned <= dec_mem_unsigned;
                idex_branch     <= dec_branch;
                idex_jump       <= dec_jump;
                idex_jalr       <= dec_jalr;
                idex_sys        <= dec_sys;
                idex_branch_f3  <= dec_branch_f3;
                idex_valid      <= if_valid;
            end

            // ------------------------------ EX/MEM
            exmem_alu       <= ex_alu_y;
            exmem_rs2       <= ex_rs2;
            exmem_pc4       <= idex_pc + 64'd4;
            exmem_rd        <= idex_rd;
            exmem_wb_sel    <= idex_wb_sel;
            exmem_mem_size  <= idex_mem_size;
            exmem_reg_we    <= idex_reg_we;
            exmem_mem_read  <= idex_mem_read;
            exmem_mem_write <= idex_mem_write;
            exmem_mem_unsigned <= idex_mem_unsigned;
            exmem_sys       <= idex_sys;
            exmem_valid     <= idex_valid;

            // ------------------------------ MEM/WB
            memwb_data   <= (exmem_wb_sel == `WB_ALU) ? exmem_alu :
                            (exmem_wb_sel == `WB_PC4) ? exmem_pc4 :
                                                        mem_load_data;
            memwb_rd     <= exmem_rd;
            memwb_reg_we <= exmem_reg_we;
            memwb_sys    <= exmem_sys;
            memwb_valid  <= exmem_valid;
        end
    end

endmodule
