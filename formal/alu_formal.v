// Formal ALU proof.
//
// The reference model is written from the RISC-V definition using bit-level
// building blocks (ripple-carry adders, barrel shifters, an MSB-first
// magnitude comparator) rather than Verilog operators, so this is a real
// equivalence check and not a restatement of the RTL.

`include "defs.vh"

module alu_formal (
    input  wire [3:0]  op,
    input  wire [63:0] a,
    input  wire [63:0] b,
    output wire        err
);

    wire [63:0] y;

    alu dut (
        .op (op),
        .a  (a),
        .b  (b),
        .y  (y)
    );

    // ------------------------------------------------------------------
    // Bit-level reference blocks
    // ------------------------------------------------------------------
    function [63:0] ref_add;
        input [63:0] x;
        input [63:0] y;
        reg carry;
        integer i;
        begin
            carry = 1'b0;
            for (i = 0; i < 64; i = i + 1) begin
                ref_add[i] = x[i] ^ y[i] ^ carry;
                carry = (x[i] & y[i]) | (carry & (x[i] ^ y[i]));
            end
        end
    endfunction

    function [31:0] ref_add32;
        input [31:0] x;
        input [31:0] y;
        reg carry;
        integer i;
        begin
            carry = 1'b0;
            for (i = 0; i < 32; i = i + 1) begin
                ref_add32[i] = x[i] ^ y[i] ^ carry;
                carry = (x[i] & y[i]) | (carry & (x[i] ^ y[i]));
            end
        end
    endfunction

    // MSB-first magnitude comparison: find the first differing bit.
    function ref_ltu;
        input [63:0] x;
        input [63:0] y;
        reg decided;
        integer i;
        begin
            ref_ltu = 1'b0;
            decided = 1'b0;
            for (i = 63; i >= 0; i = i - 1) begin
                if (!decided && (x[i] != y[i])) begin
                    ref_ltu = y[i];
                    decided = 1'b1;
                end
            end
        end
    endfunction

    function ref_lt;
        input [63:0] x;
        input [63:0] y;
        begin
            if (x[63] != y[63])
                ref_lt = x[63];
            else
                ref_lt = ref_ltu(x, y);
        end
    endfunction

    // Barrel shifters built from six conditional stages.
    function [63:0] ref_sll;
        input [63:0] x;
        input [5:0]  k;
        integer i;
        begin
            ref_sll = x;
            for (i = 0; i < 6; i = i + 1)
                if (k[i])
                    ref_sll = ref_sll << (1 << i);
        end
    endfunction

    function [63:0] ref_srl;
        input [63:0] x;
        input [5:0]  k;
        integer i;
        begin
            ref_srl = x;
            for (i = 0; i < 6; i = i + 1)
                if (k[i])
                    ref_srl = ref_srl >> (1 << i);
        end
    endfunction

    function [63:0] ref_sra;
        input [63:0] x;
        input [5:0]  k;
        integer i;
        begin
            ref_sra = x;
            for (i = 0; i < 6; i = i + 1)
                if (k[i])
                    ref_sra = (ref_sra >> (1 << i))
                              | ({{64{ref_sra[63]}}} << (64 - (1 << i)));
        end
    endfunction

    function [31:0] ref_sll32;
        input [31:0] x;
        input [4:0]  k;
        integer i;
        begin
            ref_sll32 = x;
            for (i = 0; i < 5; i = i + 1)
                if (k[i])
                    ref_sll32 = ref_sll32 << (1 << i);
        end
    endfunction

    function [31:0] ref_srl32;
        input [31:0] x;
        input [4:0]  k;
        integer i;
        begin
            ref_srl32 = x;
            for (i = 0; i < 5; i = i + 1)
                if (k[i])
                    ref_srl32 = ref_srl32 >> (1 << i);
        end
    endfunction

    function [31:0] ref_sra32;
        input [31:0] x;
        input [4:0]  k;
        integer i;
        begin
            ref_sra32 = x;
            for (i = 0; i < 5; i = i + 1)
                if (k[i])
                    ref_sra32 = (ref_sra32 >> (1 << i))
                                | ({{32{ref_sra32[31]}}} << (32 - (1 << i)));
        end
    endfunction

    // ------------------------------------------------------------------
    // Reference result for the selected operation
    // ------------------------------------------------------------------
    wire [63:0] not_b = ~b;
    wire [63:0] neg_b = ref_add(not_b, 64'd1);

    wire [31:0] a32 = a[31:0];
    wire [31:0] b32 = b[31:0];
    wire [31:0] addw32 = ref_add32(a32, b32);
    wire [31:0] subw32 = ref_add32(a32, ref_add32(~b32, 32'd1));
    wire [31:0] sllw32 = ref_sll32(a32, b[4:0]);
    wire [31:0] srlw32 = ref_srl32(a32, b[4:0]);
    wire [31:0] sraw32 = ref_sra32(a32, b[4:0]);

    reg [63:0] ref;

    always @* begin
        case (op)
            `ALU_ADD:    ref = ref_add(a, b);
            `ALU_SUB:    ref = ref_add(a, neg_b);
            `ALU_SLL:    ref = ref_sll(a, b[5:0]);
            `ALU_SLT:    ref = {{63{1'b0}}, ref_lt(a, b)};
            `ALU_SLTU:   ref = {{63{1'b0}}, ref_ltu(a, b)};
            `ALU_XOR:    ref = a ^ b;
            `ALU_SRL:    ref = ref_srl(a, b[5:0]);
            `ALU_SRA:    ref = ref_sra(a, b[5:0]);
            `ALU_OR:     ref = a | b;
            `ALU_AND:    ref = a & b;
            `ALU_PASS_B: ref = b;
            `ALU_ADDW:   ref = {{32{addw32[31]}}, addw32};
            `ALU_SUBW:   ref = {{32{subw32[31]}}, subw32};
            `ALU_SLLW:   ref = {{32{sllw32[31]}}, sllw32};
            `ALU_SRLW:   ref = {{32{srlw32[31]}}, srlw32};
            `ALU_SRAW:   ref = {{32{sraw32[31]}}, sraw32};
            default:     ref = 64'd0;
        endcase
    end

    assign err = (y != ref);

endmodule
