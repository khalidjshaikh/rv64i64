//
// 32 x 64-bit integer register file (RV64I).
//
// Two combinational read ports and one write port.  x0 is hardwired to zero.
//
// The read ports implement a write-through bypass: if the write port targets
// the register being read, the write data is returned in the same cycle.
// Without this, an instruction in ID that consumes a value produced three
// instructions earlier would need a stall; the bypass removes that hazard.
//
`timescale 1ns / 1ps

`include "defs.vh"

module regfile (
    input  wire        clk,
    input  wire        rst,
    input  wire        we,
    input  wire [4:0]  waddr,
    input  wire [63:0] wdata,
    input  wire [4:0]  raddr1,
    output wire [63:0] rdata1,
    input  wire [4:0]  raddr2,
    output wire [63:0] rdata2
);

    reg [63:0] regs [0:31];
    integer i;

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 32; i = i + 1)
                regs[i] <= 64'd0;
        end else if (we && (waddr != 5'd0)) begin
            regs[waddr] <= wdata;
        end
    end

    assign rdata1 = (raddr1 == 5'd0)            ? 64'd0 :
                    (we && (raddr1 == waddr))   ? wdata  :
                                                  regs[raddr1];

    assign rdata2 = (raddr2 == 5'd0)            ? 64'd0 :
                    (we && (raddr2 == waddr))   ? wdata  :
                                                  regs[raddr2];

endmodule
