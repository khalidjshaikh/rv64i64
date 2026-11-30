#!/usr/bin/env python3
"""Cross-check one RTL simulation against the reference emulator.

Checks, in order:
  1. the console logs are identical,
  2. the complete final memory images are identical,
  3. the program's own failure counter (at RESULT_ADDR) is zero.

Usage: check.py <name> <rtl.log> <emu.log> <rtl.mem> <emu.mem>
"""

import argparse
import sys

RESULT_ADDR = 0x3000


def read_lines(path):
    with open(path) as f:
        return [ln.strip() for ln in f if ln.strip()]


def read_mem(path):
    return [int(ln.strip(), 16) for ln in read_lines(path)]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("name")
    ap.add_argument("rtl_log")
    ap.add_argument("emu_log")
    ap.add_argument("rtl_mem")
    ap.add_argument("emu_mem")
    ap.add_argument("--result-addr", type=lambda x: int(x, 0), default=RESULT_ADDR)
    args = ap.parse_args(argv)

    problems = []

    rtl_log = read_lines(args.rtl_log)
    emu_log = read_lines(args.emu_log)
    if rtl_log != emu_log:
        problems.append("console logs differ (%d vs %d lines)"
                        % (len(rtl_log), len(emu_log)))
        for i, (a, b) in enumerate(zip(rtl_log, emu_log)):
            if a != b:
                problems.append("  first difference at line %d: rtl=%s emu=%s"
                                % (i + 1, a, b))
                break

    rtl_mem = read_mem(args.rtl_mem)
    emu_mem = read_mem(args.emu_mem)
    if rtl_mem != emu_mem:
        if len(rtl_mem) != len(emu_mem):
            problems.append("memory dump sizes differ (%d vs %d bytes)"
                            % (len(rtl_mem), len(emu_mem)))
        first = None
        for i, (a, b) in enumerate(zip(rtl_mem, emu_mem)):
            if a != b:
                first = (i, a, b)
                break
        if first:
            i, a, b = first
            problems.append("memory differs at 0x%08x: rtl=%02x emu=%02x"
                            % (i, a, b))
        else:
            problems.append("memory dumps differ")

    result = 0
    ok_result = True
    for i in range(8):
        a = args.result_addr + i
        if a < len(rtl_mem):
            result |= rtl_mem[a] << (8 * i)
        else:
            ok_result = False
    if ok_result:
        if result != 0:
            problems.append("program reported %d failed self-checks "
                            "(result word at 0x%08x)"
                            % (result, args.result_addr))
    else:
        problems.append("result address 0x%08x is outside the memory image"
                        % args.result_addr)

    if problems:
        print("FAIL %s" % args.name)
        for p in problems:
            print("     %s" % p)
        return 1

    print("PASS %s  (%d console lines, %d bytes of memory match)"
          % (args.name, len(rtl_log), len(rtl_mem)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
