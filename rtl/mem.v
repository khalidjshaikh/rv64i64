//
// Byte-addressable unified instruction/data memory.
//
// The instruction port is combinational (the fetch stage needs the word in
// the same cycle as the PC), the data port has combinational reads and a
// synchronous write.  Accesses are little-endian and need not be aligned:
// the read data is assembled from eight byte lanes and the write enables are
// derived from the address and size.
//
// Contents are loaded by the testbench, so the RAM itself has no initial
// value and synthesises as a plain memory.
//
`timescale 1ns / 1ps

`include "defs.vh"

module mem #(
    parameter MEM_BYTES = `MEM_BYTES
) (
    input  wire        clk,

    input  wire [63:0] iaddr,
    output reg  [31:0] irdata,

    input  wire [63:0] daddr,
    output reg  [63:0] drdata,
    input  wire [63:0] dwdata,
    input  wire        dwe,
    input  wire [1:0]  dsize,
    input  wire        duns
);

    localparam AW = $clog2(MEM_BYTES);

    reg [7:0] m [0:MEM_BYTES-1];

    wire [AW-1:0] ia = iaddr[AW-1:0];
    wire [AW-1:0] da = daddr[AW-1:0];

    wire i_in_range = (iaddr[63:AW] == {64-AW{1'b0}});
    wire d_in_range = (daddr[63:AW] == {64-AW{1'b0}});

    // -----------------------------------------------------------------------
    // Instruction fetch (combinational, 32-bit little-endian)
    // -----------------------------------------------------------------------
    always @* begin
        if (i_in_range)
            irdata = {m[ia + 3'd3], m[ia + 3'd2], m[ia + 3'd1], m[ia]};
        else
            irdata = 32'd0;
    end

    // -----------------------------------------------------------------------
    // Data read (combinational, unaligned, sign/zero extended)
    // -----------------------------------------------------------------------
    wire [63:0] raw = {m[da + 3'd7], m[da + 3'd6], m[da + 3'd5], m[da + 3'd4],
                       m[da + 3'd3], m[da + 3'd2], m[da + 3'd1], m[da]};

    always @* begin
        if (!d_in_range) begin
            drdata = 64'd0;
        end else begin
            case (dsize)
                `SZ_B: drdata = duns ? {56'd0, raw[7:0]}
                                     : {{56{raw[7]}}, raw[7:0]};
                `SZ_H: drdata = duns ? {48'd0, raw[15:0]}
                                     : {{48{raw[15]}}, raw[15:0]};
                `SZ_W: drdata = duns ? {32'd0, raw[31:0]}
                                     : {{32{raw[31]}}, raw[31:0]};
                default: drdata = raw;
            endcase
        end
    end

    // -----------------------------------------------------------------------
    // Data write (synchronous, byte enables from address/size)
    // -----------------------------------------------------------------------
    always @(posedge clk) begin
        if (dwe && d_in_range) begin
            case (dsize)
                `SZ_B: begin
                    m[da] <= dwdata[7:0];
                end
                `SZ_H: begin
                    m[da]       <= dwdata[7:0];
                    m[da + 1]   <= dwdata[15:8];
                end
                `SZ_W: begin
                    m[da]       <= dwdata[7:0];
                    m[da + 1]   <= dwdata[15:8];
                    m[da + 2]   <= dwdata[23:16];
                    m[da + 3]   <= dwdata[31:24];
                end
                default: begin
                    m[da]       <= dwdata[7:0];
                    m[da + 1]   <= dwdata[15:8];
                    m[da + 2]   <= dwdata[23:16];
                    m[da + 3]   <= dwdata[31:24];
                    m[da + 4]   <= dwdata[39:32];
                    m[da + 5]   <= dwdata[47:40];
                    m[da + 6]   <= dwdata[55:48];
                    m[da + 7]   <= dwdata[63:56];
                end
            endcase
        end
    end

endmodule
