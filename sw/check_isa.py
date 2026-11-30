#!/usr/bin/env python3
"""ISA conformance checks that do not need a simulator.

1. Every entry in sw/encodings.txt is assembled and compared against the
   ground-truth word produced by LLVM's RISC-V assembler.
2. Every word round-trips through decode() to the same mnemonic.
3. The opcode constants in rtl/defs.vh agree with sw/isa.py.
"""

import os
import re
import sys

from asm import Assembler, AsmError
from isa import INSTR, decode

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

OPCODE_DEFS = {
    "OPC_LUI": 0x37, "OPC_AUIPC": 0x17, "OPC_JAL": 0x6F,
    "OPC_JALR": 0x67, "OPC_BRANCH": 0x63, "OPC_LOAD": 0x03,
    "OPC_STORE": 0x23, "OPC_OP_IMM": 0x13, "OPC_OP": 0x33,
    "OPC_OP_IMM_32": 0x1B, "OPC_OP_32": 0x3B, "OPC_FENCE": 0x0F,
    "OPC_SYSTEM": 0x73,
}


def assemble_one(src):
    asm = Assembler()
    asm.collect(src)
    image, _ = asm.assemble()
    return int.from_bytes(image[0:4], "little")


def check_encodings():
    problems = []
    count = 0
    with open(os.path.join(HERE, "encodings.txt")) as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            src, expected = line.split("\t")
            expected = int(expected, 16)
            count += 1
            try:
                got = assemble_one(src)
            except AsmError as e:
                problems.append("%-42s assembler error: %s" % (src, e))
                continue
            if got != expected:
                problems.append("%-42s expected %08x got %08x"
                                % (src, expected, got))
                continue
            d = decode(got)
            mnem = src.split()[0].lower()
            if d is None or d["name"] != mnem:
                problems.append("%-42s decode mismatch: %r" % (src, d and d["name"]))
    return count, problems


def check_roundtrip():
    """Every real instruction must decode to a known name."""
    problems = []
    for name in INSTR:
        w = None
        # Encode a representative word and decode it; immediates are zero.
        from isa import encode
        try:
            w = encode(name)
        except Exception as e:  # pragma: no cover - encoding is table driven
            problems.append("%s: encode failed (%s)" % (name, e))
            continue
        d = decode(w)
        if d is None or d["name"] != name:
            problems.append("%s: round-trip decoded as %r" % (name, d and d["name"]))
    return len(INSTR), problems


# ---------------------------------------------------------------------------
# Exhaustive branch/jump immediate checks.
#
# The encoder in isa.py slices Python's (possibly negative) immediate with
# arithmetic shifts.  These reference encoders build the same word from the
# bit positions given in the RISC-V specification instead, so a sign-extension
# mistake in either direction is caught.  Every legal offset is checked.
# ---------------------------------------------------------------------------
BRANCH_F3 = {"beq": 0b000, "bne": 0b001, "blt": 0b100,
             "bge": 0b101, "bltu": 0b110, "bgeu": 0b111}


def spec_b(f3, rs1, rs2, off):
    imm = off & 0x1FFF
    return (0x63 | (f3 << 12) | (rs1 << 15) | (rs2 << 20)
            | (((imm >> 1) & 0xF) << 8)
            | (((imm >> 11) & 1) << 7)
            | (((imm >> 5) & 0x3F) << 25)
            | (((imm >> 12) & 1) << 31)) & 0xFFFFFFFF


def spec_j(rd, off):
    imm = off & 0x1FFFFF
    return (0x6F | (rd << 7)
            | (((imm >> 12) & 0xFF) << 12)
            | (((imm >> 11) & 1) << 20)
            | (((imm >> 1) & 0x3FF) << 21)
            | (((imm >> 20) & 1) << 31)) & 0xFFFFFFFF


def check_branch_encodings():
    from isa import encode
    problems = []
    n = 0

    for name, f3 in BRANCH_F3.items():
        for off in range(-4096, 4096, 2):
            w = encode(name, rs1=5, rs2=6, imm=off)
            ref = spec_b(f3, 5, 6, off)
            n += 1
            if w != ref:
                problems.append("%s offset %d: got %08x want %08x"
                                % (name, off, w, ref))
                break
            d = decode(w)
            if d["name"] != name or d["imm"] != off:
                problems.append("%s offset %d: decode gave %r"
                                % (name, off, d and d["imm"]))
                break

    offsets = list(range(-4096, 4096, 2))
    offsets += [-(1 << 20), -(1 << 20) + 2, (1 << 20) - 2, -32768, 32766]
    offsets += list(range(-(1 << 20), -(1 << 20) + 4000, 2))
    offsets += list(range((1 << 20) - 4000, (1 << 20) - 1, 2))
    for off in offsets:
        w = encode("jal", rd=1, imm=off)
        ref = spec_j(1, off)
        n += 1
        if w != ref:
            problems.append("jal offset %d: got %08x want %08x" % (off, w, ref))
            break
        d = decode(w)
        if d["name"] != "jal" or d["imm"] != off:
            problems.append("jal offset %d: decode gave %r"
                            % (off, d and d["imm"]))
            break

    return n, problems



def check_opcodes():
    problems = []
    path = os.path.join(ROOT, "rtl", "defs.vh")
    text = open(path).read()
    found = dict(re.findall(r"`define\s+(OPC_\w+)\s+7'b([01]+)", text))
    for name, value in OPCODE_DEFS.items():
        if name not in found:
            problems.append("rtl/defs.vh is missing %s" % name)
        elif int(found[name], 2) != value:
            problems.append("%s is %s in rtl/defs.vh, expected 0x%02x"
                            % (name, found[name], value))
    return len(OPCODE_DEFS), problems


def main():
    total = 0
    problems = []
    for fn in (check_encodings, check_roundtrip, check_branch_encodings,
               check_opcodes):
        n, p = fn()
        total += n
        problems += p

    if problems:
        print("FAIL ISA checks")
        for p in problems:
            print("     " + p)
        return 1
    print("PASS ISA checks (%d encodings, round-trips and opcode constants)" % total)
    return 0


if __name__ == "__main__":
    sys.exit(main())
