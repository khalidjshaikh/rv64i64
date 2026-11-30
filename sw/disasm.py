#!/usr/bin/env python3
"""Disassembler for rv64i64 images."""

import argparse
import sys

from isa import ABI_NAMES, decode


def fmt_d(inst):
    """Format a decoded instruction using ABI register names."""
    if inst is None:
        return None
    n = inst["name"]
    rd, rs1, rs2, imm = inst["rd"], inst["rs1"], inst["rs2"], inst["imm"]
    R = ABI_NAMES

    if n in ("lui", "auipc"):
        return "%-7s %s, 0x%x" % (n, R[rd], imm & 0xFFFFF)
    if n == "jal":
        return "%-7s %s, %+d" % (n, R[rd], imm)
    if n == "jalr":
        return "%-7s %s, %d(%s)" % (n, R[rd], imm, R[rs1])
    if n in ("beq", "bne", "blt", "bge", "bltu", "bgeu"):
        return "%-7s %s, %s, %+d" % (n, R[rs1], R[rs2], imm)
    if n in ("lb", "lh", "lw", "ld", "lbu", "lhu", "lwu"):
        return "%-7s %s, %d(%s)" % (n, R[rd], imm, R[rs1])
    if n in ("sb", "sh", "sw", "sd"):
        return "%-7s %s, %d(%s)" % (n, R[rs2], imm, R[rs1])
    if n in ("slli", "srli", "srai", "slliw", "srliw", "sraiw"):
        return "%-7s %s, %s, %d" % (n, R[rd], R[rs1], imm)
    if n in ("addi", "slti", "sltiu", "xori", "ori", "andi", "addiw"):
        return "%-7s %s, %s, %d" % (n, R[rd], R[rs1], imm)
    if n in ("add", "sub", "sll", "slt", "sltu", "xor", "srl", "sra", "or",
             "and", "addw", "subw", "sllw", "srlw", "sraw"):
        return "%-7s %s, %s, %s" % (n, R[rd], R[rs1], R[rs2])
    if n in ("ecall", "ebreak", "fence", "fence.i"):
        return n
    return n


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("image")
    ap.add_argument("-s", "--start", type=lambda x: int(x, 0), default=0)
    ap.add_argument("-e", "--end", type=lambda x: int(x, 0), default=None)
    args = ap.parse_args(argv)

    with open(args.image) as f:
        image = bytes(int(line.strip(), 16) for line in f if line.strip())

    end = args.end if args.end is not None else len(image)
    pc = args.start
    while pc + 4 <= end:
        w = int.from_bytes(image[pc:pc + 4], "little")
        d = decode(w)
        text = fmt_d(d)
        if text is None:
            text = ".word   0x%08x" % w
        print("%08x: %08x  %s" % (pc, w, text))
        pc += 4
    return 0


if __name__ == "__main__":
    sys.exit(main())
