#!/usr/bin/env python3
"""Randomized differential test: RTL simulation vs the reference emulator.

Generates random straight-line programs (no backward branches, so they always
terminate), runs them on the RTL testbench and in the emulator, and compares
the complete final memory image byte for byte.

The instruction mix is chosen to hammer the interesting parts of the pipeline:
dependent ALU chains, every load/store width at random scratch addresses,
store-data coming from loads, and forward branches/jumps that must squash the
shadow instructions.

Usage: fuzz.py [--iters N] [--length N] [--seed S] [--keep]
"""

import argparse
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
BUILD = os.path.join(ROOT, "build")

# Registers x8..x11 are permanent scratch base pointers, x26 is the result
# pointer and x28 the console pointer.  Everything else is fair game.
BASES = [8, 9, 10, 11]
SPECIAL = {0, 8, 9, 10, 11, 26, 28}
GENERAL = [i for i in range(1, 32) if i not in SPECIAL]

R_OPS = ["add", "sub", "sll", "srl", "sra", "slt", "sltu",
         "xor", "or", "and", "addw", "subw", "sllw", "srlw", "sraw"]
I_OPS = ["addi", "slti", "sltiu", "xori", "ori", "andi", "addiw"]
SHIFT_OPS = [("slli", 63), ("srli", 63), ("srai", 63),
             ("slliw", 31), ("srliw", 31), ("sraiw", 31)]
LOADS = ["lb", "lh", "lw", "ld", "lbu", "lhu", "lwu"]
STORES = ["sb", "sh", "sw", "sd"]
BRANCHES = ["beq", "bne", "blt", "bge", "bltu", "bgeu"]


def r(rng, pool):
    return "x%d" % rng.choice(pool)


def random_insn(rng):
    kind = rng.random()
    if kind < 0.34:
        return "%s %s, %s, %s" % (rng.choice(R_OPS), r(rng, GENERAL),
                                  r(rng, GENERAL), r(rng, GENERAL))
    if kind < 0.56:
        return "%s %s, %s, %d" % (rng.choice(I_OPS), r(rng, GENERAL),
                                  r(rng, GENERAL), rng.randint(-2048, 2047))
    if kind < 0.68:
        op, hi = rng.choice(SHIFT_OPS)
        return "%s %s, %s, %d" % (op, r(rng, GENERAL), r(rng, GENERAL),
                                  rng.randrange(0, hi + 1))
    if kind < 0.80:
        return "%s %s, %d(%s)" % (rng.choice(LOADS), r(rng, GENERAL),
                                  rng.randrange(0, 16), r(rng, BASES))
    if kind < 0.90:
        return "%s %s, %d(%s)" % (rng.choice(STORES), r(rng, GENERAL),
                                  rng.randrange(0, 16), r(rng, BASES))
    if kind < 0.96:
        return "lui %s, 0x%x" % (r(rng, GENERAL), rng.randrange(0, 1 << 20))
    return "auipc %s, 0x%x" % (r(rng, GENERAL), rng.randrange(0, 1 << 20))


def generate(seed, length):
    rng = random.Random(seed)
    body = [random_insn(rng) for _ in range(length)]

    labels = {}                      # target index -> list of local labels

    control = max(1, length // 10)
    for k in range(control):
        i = rng.randrange(0, length - 1)
        skip = rng.randint(1, min(4, length - 1 - i))
        target = i + 1 + skip
        name = str(2000 + k)

        if rng.random() < 0.5:
            body[i] = "%s %s, %s, %sf" % (rng.choice(BRANCHES),
                                          r(rng, GENERAL), r(rng, GENERAL), name)
        else:
            rd = rng.choice(["x0"] * 3 + [r(rng, GENERAL)])
            body[i] = "jal %s, %sf" % (rd, name)
        labels.setdefault(target, []).append(name + ":")

    out = []
    out.append("# fuzz program, seed %d" % seed)
    out.append(".equ OUT, -16")
    out.append(".equ RES, 0x3000")
    out.append(".text")
    out.append("_start:")
    out.append("    li   s11, OUT")
    out.append("    li   s10, RES")
    for b in BASES:
        out.append("    li   x%d, 0x%x" % (b, 0x2800 + 0x100 * (b - BASES[0])))
    for i, insn in enumerate(body):
        for lab in labels.get(i, []):
            out.append(lab)
        out.append("    " + insn)
    for lab in labels.get(len(body), []):
        out.append(lab)
    out.append("    li   x5, 0x3100")
    for i in range(1, 32):
        out.append("    sd   x%d, %d(x5)" % (i, 8 * (i - 1)))
    out.append("    li   x5, 0")
    out.append("    li   x6, 0x3000")
    out.append("    sd   x5, 0(x6)")
    out.append("    ecall")
    out.append("")
    out.append(".org 0x2000")
    return "\n".join(out)


def run(cmd, **kw):
    subprocess.run(cmd, check=True, **kw)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--iters", type=int, default=25)
    ap.add_argument("--length", type=int, default=200)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--keep", action="store_true",
                    help="keep generated sources and dumps")
    args = ap.parse_args()

    os.makedirs(BUILD, exist_ok=True)
    tb = os.path.join(BUILD, "tb.vvp")
    if not os.path.exists(tb):
        print("fuzz: build/tb.vvp is missing; run `make build/tb.vvp` first",
              file=sys.stderr)
        return 1

    failures = 0
    for it in range(args.iters):
        seed = args.seed + it
        stem = os.path.join(BUILD, "fuzz_%d" % seed)
        src = stem + ".s"
        hexf = stem + ".hex"

        with open(src, "w") as f:
            f.write(generate(seed, args.length))

        try:
            run([sys.executable, os.path.join(HERE, "asm.py"), src, "-o", hexf],
                stdout=subprocess.DEVNULL)
            run(["vvp", tb, "+prog=" + hexf,
                 "+log=" + stem + ".rtl.log", "+dump=" + stem + ".rtl.mem",
                 "+maxcycles=200000"], stdout=subprocess.DEVNULL)
            run([sys.executable, os.path.join(HERE, "emu.py"), hexf,
                 "-o", stem + ".emu.log", "-d", stem + ".emu.mem"],
                stdout=subprocess.DEVNULL)
            chk = subprocess.run(
                [sys.executable, os.path.join(HERE, "check.py"), "fuzz_%d" % seed,
                 stem + ".rtl.log", stem + ".emu.log",
                 stem + ".rtl.mem", stem + ".emu.mem"],
                capture_output=True, text=True)
            if chk.returncode != 0:
                print(chk.stdout.rstrip())
                print(chk.stderr.rstrip())
                raise subprocess.CalledProcessError(chk.returncode, "check.py")
        except subprocess.CalledProcessError:
            print("FAIL fuzz seed %d (source kept at %s)" % (seed, src))
            failures += 1
            continue
        else:
            print("PASS fuzz seed %d" % seed)

        if not args.keep:
            for ext in (".s", ".hex", ".rtl.log", ".rtl.mem",
                        ".emu.log", ".emu.mem"):
                try:
                    os.remove(stem + ext)
                except OSError:
                    pass

    print("%d/%d random programs matched the emulator"
          % (args.iters - failures, args.iters))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
