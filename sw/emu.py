#!/usr/bin/env python3
"""Reference emulator for the rv64i64 core (the golden model).

Executes exactly the same byte image as the RTL simulation and produces the
same two artefacts:

  --log   one line per 64-bit store to the memory-mapped output register
  --dump  the complete final memory image, one hex byte per line

Differences between the RTL and this model are treated as bugs in either.
"""

import argparse
import sys

from isa import MASK64, decode, s64, sext, sext32

IO_ADDR = 0xFFFF_FFFF_FFFF_FFF0


class Emulator:
    def __init__(self, image, mem_bytes=16384):
        self.mem_bytes = mem_bytes
        self.aw = max(1, (mem_bytes - 1).bit_length())
        self.mem = bytearray(mem_bytes)
        n = min(len(image), mem_bytes)
        self.mem[:n] = image[:n]
        self.regs = [0] * 32
        self.pc = 0
        self.halted = False
        self.log = []
        self.icount = 0

    # -- memory ------------------------------------------------------------
    def _in_range(self, addr):
        return (addr >> self.aw) == 0

    def load_bytes(self, addr, n):
        if addr == IO_ADDR or not self._in_range(addr):
            return bytes(n)
        mask = self.mem_bytes - 1
        out = bytearray(n)
        for i in range(n):
            out[i] = self.mem[(addr + i) & mask]
        return bytes(out)

    def store_bytes(self, addr, data):
        if addr == IO_ADDR:
            val = int.from_bytes(data[:8].ljust(8, b"\x00"), "little")
            self.log.append("%016x" % (val & MASK64))
            return
        if not self._in_range(addr):
            return
        mask = self.mem_bytes - 1
        for i, b in enumerate(data):
            self.mem[(addr + i) & mask] = b

    def ld(self, addr, size, signed):
        raw = int.from_bytes(self.load_bytes(addr, size), "little")
        if signed:
            return sext(raw, 8 * size) & MASK64
        return raw & MASK64

    # -- registers ---------------------------------------------------------
    def setr(self, i, v):
        if i != 0:
            self.regs[i] = v & MASK64

    def getr(self, i):
        return 0 if i == 0 else self.regs[i]

    # -- execution ---------------------------------------------------------
    def step(self):
        w = int.from_bytes(self.load_bytes(self.pc, 4), "little")
        d = decode(w)
        self.icount += 1
        pc = self.pc
        nxt = (pc + 4) & MASK64

        if d is None:
            self.pc = nxt
            return

        name = d["name"]
        rd, rs1, rs2, imm = d["rd"], d["rs1"], d["rs2"], d["imm"]
        a = self.getr(rs1)
        b = self.getr(rs2)

        if name == "lui":
            self.setr(rd, imm)
        elif name == "auipc":
            self.setr(rd, pc + imm)
        elif name == "jal":
            self.setr(rd, nxt)
            nxt = (pc + imm) & MASK64
        elif name == "jalr":
            self.setr(rd, nxt)
            nxt = ((a + imm) & MASK64) & ~1
        elif name in ("beq", "bne", "blt", "bge", "bltu", "bgeu"):
            taken = {
                "beq": a == b,
                "bne": a != b,
                "blt": s64(a) < s64(b),
                "bge": s64(a) >= s64(b),
                "bltu": a < b,
                "bgeu": a >= b,
            }[name]
            if taken:
                nxt = (pc + imm) & MASK64
        elif name in ("lb", "lh", "lw", "ld", "lbu", "lhu", "lwu"):
            size = {"lb": 1, "lh": 2, "lw": 4, "ld": 8,
                    "lbu": 1, "lhu": 2, "lwu": 4}[name]
            signed = not name.endswith("u")
            self.setr(rd, self.ld((a + imm) & MASK64, size, signed))
        elif name in ("sb", "sh", "sw", "sd"):
            size = {"sb": 1, "sh": 2, "sw": 4, "sd": 8}[name]
            self.store_bytes((a + imm) & MASK64,
                             (b & ((1 << (8 * size)) - 1)).to_bytes(size, "little"))
        elif name in ("addi", "slti", "sltiu", "xori", "ori", "andi"):
            if name == "addi":
                self.setr(rd, a + imm)
            elif name == "slti":
                self.setr(rd, int(s64(a) < imm))
            elif name == "sltiu":
                self.setr(rd, int(a < (imm & MASK64)))
            elif name == "xori":
                self.setr(rd, a ^ (imm & MASK64))
            elif name == "ori":
                self.setr(rd, a | (imm & MASK64))
            else:
                self.setr(rd, a & (imm & MASK64))
        elif name in ("slli", "srli", "srai"):
            sh = imm & 0x3F
            if name == "slli":
                self.setr(rd, a << sh)
            elif name == "srli":
                self.setr(rd, a >> sh)
            else:
                self.setr(rd, s64(a) >> sh)
        elif name in ("add", "sub", "sll", "slt", "sltu", "xor", "srl",
                      "sra", "or", "and"):
            if name == "add":
                self.setr(rd, a + b)
            elif name == "sub":
                self.setr(rd, a - b)
            elif name == "sll":
                self.setr(rd, a << (b & 0x3F))
            elif name == "slt":
                self.setr(rd, int(s64(a) < s64(b)))
            elif name == "sltu":
                self.setr(rd, int(a < b))
            elif name == "xor":
                self.setr(rd, a ^ b)
            elif name == "srl":
                self.setr(rd, a >> (b & 0x3F))
            elif name == "sra":
                self.setr(rd, s64(a) >> (b & 0x3F))
            elif name == "or":
                self.setr(rd, a | b)
            else:
                self.setr(rd, a & b)
        elif name in ("addiw", "slliw", "srliw", "sraiw"):
            a32 = a & 0xFFFFFFFF
            if name == "addiw":
                self.setr(rd, sext32((a + imm) & 0xFFFFFFFF))
            elif name == "slliw":
                self.setr(rd, sext32((a32 << (imm & 0x1F)) & 0xFFFFFFFF))
            elif name == "srliw":
                self.setr(rd, sext32(a32 >> (imm & 0x1F)))
            else:
                self.setr(rd, sext32(sext32(a32) >> (imm & 0x1F)))
        elif name in ("addw", "subw", "sllw", "srlw", "sraw"):
            a32 = a & 0xFFFFFFFF
            b32 = b & 0xFFFFFFFF
            if name == "addw":
                self.setr(rd, sext32((a32 + b32) & 0xFFFFFFFF))
            elif name == "subw":
                self.setr(rd, sext32((a32 - b32) & 0xFFFFFFFF))
            elif name == "sllw":
                self.setr(rd, sext32((a32 << (b & 0x1F)) & 0xFFFFFFFF))
            elif name == "srlw":
                self.setr(rd, sext32(a32 >> (b & 0x1F)))
            else:
                self.setr(rd, sext32(sext32(a32) >> (b & 0x1F)))
        elif name in ("fence", "fence.i"):
            pass
        elif name in ("ecall", "ebreak"):
            self.halted = True
        # unknown -> no-op, matching the RTL decoder

        self.pc = nxt

    def run(self, max_inst=2_000_000):
        while not self.halted and self.icount < max_inst:
            self.step()
        if not self.halted:
            raise RuntimeError("emulator did not halt after %d instructions"
                               % self.icount)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("image")
    ap.add_argument("-o", "--log", help="console log output")
    ap.add_argument("-d", "--dump", help="final memory dump output")
    ap.add_argument("-m", "--mem-bytes", type=int, default=16384)
    ap.add_argument("-n", "--max-inst", type=int, default=2_000_000)
    args = ap.parse_args(argv)

    with open(args.image) as f:
        image = bytes(int(line.strip(), 16) for line in f if line.strip())

    emu = Emulator(image, args.mem_bytes)
    try:
        emu.run(args.max_inst)
    except RuntimeError as e:
        print("emu: %s" % e, file=sys.stderr)
        return 1

    if args.log:
        with open(args.log, "w") as f:
            for line in emu.log:
                f.write(line + "\n")

    if args.dump:
        with open(args.dump, "w") as f:
            for b in emu.mem:
                f.write("%02x\n" % b)

    print("emu: halted after %d instructions" % emu.icount)
    return 0


if __name__ == "__main__":
    sys.exit(main())
