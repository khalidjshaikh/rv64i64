//
// rv64i64 SoC: core + unified memory + memory-mapped console output.
//
`timescale 1ns / 1ps

`include "defs.vh"

module soc #(
    parameter MEM_BYTES = `MEM_BYTES
) (
    input  wire        clk,
    input  wire        rst,
    output wire        halt,
    output wire        io_we,
    output wire [63:0] io_wdata
);

    wire [63:0] imem_addr;
    wire [31:0] imem_rdata;

    wire [63:0] dmem_addr;
    wire [63:0] dmem_wdata;
    wire        dmem_we;
    wire [1:0]  dmem_size;
    wire        dmem_unsigned;
    wire [63:0] dmem_rdata;

    core u_core (
        .clk           (clk),
        .rst           (rst),
        .imem_addr     (imem_addr),
        .imem_rdata    (imem_rdata),
        .dmem_addr     (dmem_addr),
        .dmem_wdata    (dmem_wdata),
        .dmem_we       (dmem_we),
        .dmem_size     (dmem_size),
        .dmem_unsigned (dmem_unsigned),
        .dmem_rdata    (dmem_rdata),
        .io_we         (io_we),
        .io_wdata      (io_wdata),
        .halt          (halt)
    );

    mem #(
        .MEM_BYTES (MEM_BYTES)
    ) u_mem (
        .clk    (clk),
        .iaddr  (imem_addr),
        .irdata (imem_rdata),
        .daddr  (dmem_addr),
        .drdata (dmem_rdata),
        .dwdata (dmem_wdata),
        .dwe    (dmem_we),
        .dsize  (dmem_size),
        .duns   (dmem_unsigned)
    );

endmodule
