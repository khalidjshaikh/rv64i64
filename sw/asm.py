#!/usr/bin/env python3
"""Assembler for the rv64i64 core.

Supports the RV64I base integer instruction set plus a sensible set of
pseudo-instructions (li, la, call, mv, j, ret, beqz, ...), labels, local
numeric labels (1f / 1b), and the usual data directives.

Outputs:
  image      one hex byte per line, ready for $readmemh-style loading
  listing    address / encoding / source
  symbols    name address
"""

import argparse
import re
import sys

from isa import (INSTR, MASK64, encode, parse_reg, sext, sext32, s64)

# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------

class AsmError(Exception):
    pass


# ---------------------------------------------------------------------------
# Expressions
# ---------------------------------------------------------------------------

_TOKEN_RE = re.compile(r"""
    \s*(
        0[xX][0-9a-fA-F]+
      | 0[bB][01]+
      | \d+[fb]
      | \d+
      | [A-Za-z_.$][\w.$]*
      | << | >>
      | [-+*/%&|^~()]
    )""", re.VERBOSE)


def tokenize_expr(text):
    toks = []
    pos = 0
    while pos < len(text):
        if text[pos:].strip() == "":
            break
        m = _TOKEN_RE.match(text, pos)
        if not m:
            raise AsmError("bad expression near %r" % text[pos:])
        toks.append(m.group(1))
        pos = m.end()
    return toks


class ExprParser:
    def __init__(self, toks, lookup):
        self.toks = toks
        self.i = 0
        self.lookup = lookup

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else None

    def take(self):
        t = self.peek()
        if t is None:
            raise AsmError("unexpected end of expression")
        self.i += 1
        return t

    def parse(self):
        v = self.expr()
        if self.peek() is not None:
            raise AsmError("trailing token %r in expression" % self.peek())
        return v

    def expr(self):
        v = self.term()
        while self.peek() in ("+", "-"):
            op = self.take()
            r = self.term()
            v = v + r if op == "+" else v - r
        return v

    def term(self):
        v = self.unary()
        while self.peek() in ("*", "/", "%", "<<", ">>", "&", "|", "^"):
            op = self.take()
            r = self.unary()
            if op == "*":
                v = v * r
            elif op == "/":
                if r == 0:
                    raise AsmError("division by zero")
                v = int(v / r)
            elif op == "%":
                if r == 0:
                    raise AsmError("division by zero")
                v = v % r
            elif op == "<<":
                v = v << r
            elif op == ">>":
                v = v >> r
            elif op == "&":
                v = v & r
            elif op == "|":
                v = v | r
            else:
                v = v ^ r
        return v

    def unary(self):
        t = self.peek()
        if t in ("-", "+", "~"):
            self.take()
            v = self.unary()
            if t == "-":
                return -v
            if t == "~":
                return ~v
            return v
        return self.primary()

    def primary(self):
        t = self.take()
        if t == "(":
            v = self.expr()
            if self.take() != ")":
                raise AsmError("missing )")
            return v
        if re.fullmatch(r"0[xX][0-9a-fA-F]+", t):
            return int(t, 16)
        if re.fullmatch(r"0[bB][01]+", t):
            return int(t, 2)
        if re.fullmatch(r"\d+", t):
            return int(t, 10)
        if re.fullmatch(r"\d+[fb]", t):
            return self.lookup(t)
        if re.fullmatch(r"[A-Za-z_.$][\w.$]*", t):
            return self.lookup(t)
        raise AsmError("unexpected token %r" % t)


def evaluate(text, lookup):
    text = text.strip()
    if text == "":
        raise AsmError("empty expression")
    return ExprParser(tokenize_expr(text), lookup).parse()


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

def split_ops(text):
    """Split an operand string on top-level commas."""
    ops, depth, cur = [], 0, ""
    for ch in text:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            ops.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip() != "":
        ops.append(cur.strip())
    return ops


def parse_mem_operand(op):
    m = re.fullmatch(r"(.*?)\(([^()]*)\)", op.strip())
    if not m:
        raise AsmError("expected offset(reg), got %r" % op)
    return m.group(1).strip(), m.group(2).strip()


def parse_string(text):
    text = text.strip()
    if len(text) < 2 or text[0] != '"' or text[-1] != '"':
        raise AsmError(".asciz expects a quoted string")
    body = text[1:-1]
    out = bytearray()
    i = 0
    while i < len(body):
        c = body[i]
        if c != "\\":
            out.append(ord(c) & 0xFF)
            i += 1
            continue
        i += 1
        if i >= len(body):
            raise AsmError("trailing backslash in string")
        e = body[i]
        i += 1
        table = {"n": 10, "t": 9, "r": 13, "0": 0, "\\": 92, '"': 34, "'": 39}
        if e in table:
            out.append(table[e])
        elif e == "x":
            hexs = body[i:i + 2]
            if not re.fullmatch(r"[0-9a-fA-F]{2}", hexs):
                raise AsmError("bad \\x escape")
            out.append(int(hexs, 16))
            i += 2
        else:
            raise AsmError("unknown escape \\%s" % e)
    return bytes(out)


def chk(v, lo, hi, what):
    if not (lo <= v <= hi):
        raise AsmError("%s out of range: %d not in [%d, %d]" % (what, v, lo, hi))


# ---------------------------------------------------------------------------
# Pseudo-instruction sizes (pass 1 does not need symbol values)
# ---------------------------------------------------------------------------
PSEUDO_SIZE = {
    "li": 2, "la": 2, "call": 2,
    "nop": 1, "mv": 1, "not": 1, "neg": 1,
    "j": 1, "jr": 1, "ret": 1,
    "seqz": 1, "snez": 1, "sltz": 1, "sgtz": 1,
    "beqz": 1, "bnez": 1, "blez": 1, "bgez": 1,
    "bltz": 1, "bgtz": 1,
    "ecall": 1, "ebreak": 1,
}

DATA_SIZE = {".byte": 1, ".half": 2, ".word": 4, ".dword": 8}


# ---------------------------------------------------------------------------
# Assembler
# ---------------------------------------------------------------------------

class Assembler:
    def __init__(self):
        self.items = []       # dicts, in layout order
        self.syms = {}
        self.num_defs = {}    # "1" -> [(stmt, addr), ...]
        self.stmt = 0

    # -- pass 1 ------------------------------------------------------------
    def add_item(self, **kw):
        kw["stmt"] = self.stmt
        self.items.append(kw)

    def collect(self, source):
        for raw in source.splitlines():
            line = strip_comment(raw).strip()
            if not line:
                self.stmt += 1
                continue

            labels, rest = parse_labels(line)
            for lab in labels:
                self.define_label(lab)

            if rest:
                self.parse_statement(rest)
            self.stmt += 1

    def define_label(self, lab):
        addr = self.cur_addr()
        if re.fullmatch(r"\d+", lab):
            self.num_defs.setdefault(lab, []).append((self.stmt, addr))
            return
        if lab in self.syms:
            raise AsmError("duplicate label %r" % lab)
        self.syms[lab] = addr

    def cur_addr(self):
        if not self.items:
            return 0
        last = self.items[-1]
        return last["addr"] + last["size"]

    def parse_statement(self, text):
        parts = text.split(None, 1)
        mnem = parts[0].lower()
        argstr = parts[1].strip() if len(parts) > 1 else ""
        addr = self.cur_addr()

        if mnem.startswith("."):
            self.parse_directive(mnem, argstr, addr)
            return

        if mnem in PSEUDO_SIZE:
            n = PSEUDO_SIZE[mnem]
        elif mnem in INSTR:
            n = 1
        else:
            raise AsmError("unknown instruction %r" % mnem)

        self.add_item(kind="insn", addr=addr, size=4 * n,
                      mnem=mnem, args=argstr, text=text)

    def parse_directive(self, mnem, argstr, addr):
        if mnem in (".text", ".data", ".bss", ".rodata"):
            return
        if mnem in (".globl", ".global", ".type", ".size", ".section"):
            return
        if mnem in (".option",):
            return

        if mnem in (".equ", ".set", ".eqv"):
            if "," not in argstr:
                raise AsmError("%s expects name, value" % mnem)
            name, val = argstr.split(",", 1)
            name = name.strip()
            v = self.eval_now(val)
            self.syms[name] = v
            return

        if mnem == ".org":
            v = self.eval_now(argstr)
            if v < addr:
                raise AsmError(".org 0x%x overlaps earlier data (at 0x%x)" % (v, addr))
            self.add_item(kind="org", addr=v, size=0, text=argstr)
            return

        if mnem in (".align", ".balign"):
            v = self.eval_now(argstr)
            align = v if mnem == ".balign" else (1 << v)
            if align <= 0 or (align & (align - 1)) != 0:
                raise AsmError("bad alignment %d" % align)
            new = (addr + align - 1) // align * align
            self.add_item(kind="org", addr=new, size=0, text=argstr)
            return

        if mnem in DATA_SIZE:
            vals = split_ops(argstr)
            if not vals:
                raise AsmError("%s needs at least one value" % mnem)
            self.add_item(kind="data", addr=addr,
                          size=DATA_SIZE[mnem] * len(vals), width=DATA_SIZE[mnem],
                          vals=vals, text="%s %s" % (mnem, argstr))
            return

        if mnem in (".zero", ".space", ".skip"):
            v = self.eval_now(argstr)
            if v < 0:
                raise AsmError(".zero needs a non-negative size")
            self.add_item(kind="zero", addr=addr, size=v, text=argstr)
            return

        if mnem in (".asciz", ".string", ".ascii"):
            data = parse_string(argstr)
            if mnem != ".ascii":
                data += b"\x00"
            self.add_item(kind="raw", addr=addr, size=len(data), data=data,
                          text="%s %s" % (mnem, argstr))
            return

        raise AsmError("unknown directive %r" % mnem)

    def eval_now(self, text):
        return evaluate(text, self.lookup_const)

    def lookup_const(self, name):
        if name in self.syms:
            return self.syms[name]
        raise AsmError("undefined symbol %r" % name)

    # -- pass 2 ------------------------------------------------------------
    def lookup_at(self, stmt):
        def lookup(name):
            if name in self.syms:
                return self.syms[name]
            m = re.fullmatch(r"(\d+)([fb])", name)
            if m:
                num, direction = m.group(1), m.group(2)
                defs = self.num_defs.get(num, [])
                if direction == "f":
                    for s, a in defs:
                        if s > stmt:
                            return a
                else:
                    for s, a in reversed(defs):
                        if s < stmt:
                            return a
                raise AsmError("no %s definition of local label %s" % (direction, num))
            raise AsmError("undefined symbol %r" % name)
        return lookup

    def assemble(self):
        total = 0
        for it in self.items:
            total = max(total, it["addr"] + it["size"])
        image = bytearray(total)

        listing = []
        for it in self.items:
            if it["kind"] == "insn":
                lookup = self.lookup_at(it["stmt"])
                words = self.expand(it, lookup)
                assert len(words) * 4 == it["size"], (it, words)
                for k, w in enumerate(words):
                    a = it["addr"] + 4 * k
                    image[a:a + 4] = w.to_bytes(4, "little")
                    listing.append((a, w, it["text"] if k == 0 else ""))
            elif it["kind"] == "data":
                lookup = self.lookup_at(it["stmt"])
                w = it["width"]
                for k, vtext in enumerate(it["vals"]):
                    v = evaluate(vtext, lookup) & ((1 << (8 * w)) - 1)
                    a = it["addr"] + k * w
                    image[a:a + w] = v.to_bytes(w, "little")
                listing.append((it["addr"], None, it["text"]))
            elif it["kind"] == "raw":
                image[it["addr"]:it["addr"] + it["size"]] = it["data"]
                listing.append((it["addr"], None, it["text"]))
            elif it["kind"] == "zero":
                listing.append((it["addr"], None, ".zero %d" % it["size"]))

        return bytes(image), listing

    # -- instruction expansion --------------------------------------------
    def expand(self, it, lookup):
        mnem = it["mnem"]
        args = split_ops(it["args"])
        pc = it["addr"]

        def want(n):
            if len(args) != n:
                raise AsmError("%s expects %d operands, got %d (%r)"
                               % (mnem, n, len(args), it["args"]))

        # ---- pseudo instructions ----
        if mnem == "li" or mnem == "la":
            want(2)
            rd = parse_reg(args[0])
            return self.materialize(rd, evaluate(args[1], lookup))

        if mnem == "call":
            want(1)
            off = evaluate(args[0], lookup) - pc
            hi, lo = self.hi_lo(off)
            return [encode("auipc", rd=1, imm=hi),
                    encode("jalr", rd=1, rs1=1, imm=lo)]

        if mnem == "nop":
            want(0)
            return [encode("addi", rd=0, rs1=0, imm=0)]

        if mnem == "mv":
            want(2)
            return [encode("addi", rd=parse_reg(args[0]), rs1=parse_reg(args[1]), imm=0)]

        if mnem == "not":
            want(2)
            return [encode("xori", rd=parse_reg(args[0]), rs1=parse_reg(args[1]), imm=-1)]

        if mnem == "neg":
            want(2)
            return [encode("sub", rd=parse_reg(args[0]), rs1=0, rs2=parse_reg(args[1]))]

        if mnem == "seqz":
            want(2)
            return [encode("sltiu", rd=parse_reg(args[0]), rs1=parse_reg(args[1]), imm=1)]

        if mnem == "snez":
            want(2)
            return [encode("sltu", rd=parse_reg(args[0]), rs1=0, rs2=parse_reg(args[1]))]

        if mnem == "sltz":
            want(2)
            return [encode("slt", rd=parse_reg(args[0]), rs1=parse_reg(args[1]), rs2=0)]

        if mnem == "sgtz":
            want(2)
            return [encode("slt", rd=parse_reg(args[0]), rs1=0, rs2=parse_reg(args[1]))]

        if mnem == "j":
            want(1)
            return self.branch_j(0, args[0], lookup, pc)

        if mnem == "jr":
            want(1)
            return [encode("jalr", rd=0, rs1=parse_reg(args[0]), imm=0)]

        if mnem == "ret":
            want(0)
            return [encode("jalr", rd=0, rs1=1, imm=0)]

        if mnem in ("beqz", "bnez", "blez", "bgez", "bltz", "bgtz"):
            want(2)
            rs = parse_reg(args[0])
            target = args[1]
            table = {
                "beqz": ("beq", rs, 0),
                "bnez": ("bne", rs, 0),
                "blez": ("bge", 0, rs),
                "bgez": ("bge", rs, 0),
                "bltz": ("blt", rs, 0),
                "bgtz": ("blt", 0, rs),
            }
            op, a, b = table[mnem]
            return self.branch_b(op, a, b, target, lookup, pc)

        # ---- real instructions ----
        if mnem in ("lui", "auipc"):
            want(2)
            rd = parse_reg(args[0])
            v = evaluate(args[1], lookup)
            chk(v, -0x80000, 0xFFFFF, "U immediate")
            return [encode(mnem, rd=rd, imm=v & 0xFFFFF)]

        if mnem == "jal":
            if len(args) == 1:
                rd, target = 1, args[0]
            elif len(args) == 2:
                rd, target = parse_reg(args[0]), args[1]
            else:
                raise AsmError("jal expects 1 or 2 operands")
            return self.branch_j(rd, target, lookup, pc)

        if mnem == "jalr":
            if len(args) == 1:
                rd, rs1, imm = 1, parse_reg(args[0]), 0
            elif len(args) == 2 and "(" in args[1]:
                rd = parse_reg(args[0])
                itext, rtext = parse_mem_operand(args[1])
                rs1 = parse_reg(rtext)
                imm = evaluate(itext, lookup) if itext else 0
            elif len(args) == 2:
                rd, rs1, imm = parse_reg(args[0]), parse_reg(args[1]), 0
            elif len(args) == 3:
                rd, rs1 = parse_reg(args[0]), parse_reg(args[1])
                imm = evaluate(args[2], lookup)
            else:
                raise AsmError("bad jalr operands")
            chk(imm, -2048, 2047, "jalr immediate")
            return [encode("jalr", rd=rd, rs1=rs1, imm=imm)]

        if mnem in ("beq", "bne", "blt", "bge", "bltu", "bgeu"):
            want(3)
            return self.branch_b(mnem, parse_reg(args[0]), parse_reg(args[1]),
                                 args[2], lookup, pc)

        if mnem in ("lb", "lh", "lw", "ld", "lbu", "lhu", "lwu"):
            want(2)
            rd = parse_reg(args[0])
            itext, rtext = parse_mem_operand(args[1])
            rs1 = parse_reg(rtext)
            imm = evaluate(itext, lookup) if itext else 0
            chk(imm, -2048, 2047, "load offset")
            return [encode(mnem, rd=rd, rs1=rs1, imm=imm)]

        if mnem in ("sb", "sh", "sw", "sd"):
            want(2)
            rs2 = parse_reg(args[0])
            itext, rtext = parse_mem_operand(args[1])
            rs1 = parse_reg(rtext)
            imm = evaluate(itext, lookup) if itext else 0
            chk(imm, -2048, 2047, "store offset")
            return [encode(mnem, rs1=rs1, rs2=rs2, imm=imm)]

        if mnem in ("slli", "srli", "srai", "slliw", "srliw", "sraiw"):
            want(3)
            rd, rs1 = parse_reg(args[0]), parse_reg(args[1])
            shamt = evaluate(args[2], lookup)
            hi = 63 if mnem.endswith("i") and not mnem.endswith("iw") else 31
            chk(shamt, 0, hi, "shift amount")
            return [encode(mnem, rd=rd, rs1=rs1, imm=shamt)]

        if mnem in ("add", "sub", "sll", "slt", "sltu", "xor", "srl", "sra",
                    "or", "and", "addw", "subw", "sllw", "srlw", "sraw"):
            want(3)
            return [encode(mnem, rd=parse_reg(args[0]), rs1=parse_reg(args[1]),
                           rs2=parse_reg(args[2]))]

        if mnem in ("addi", "slti", "sltiu", "xori", "ori", "andi", "addiw"):
            want(3)
            rd, rs1 = parse_reg(args[0]), parse_reg(args[1])
            imm = evaluate(args[2], lookup)
            chk(imm, -2048, 2047, "immediate")
            return [encode(mnem, rd=rd, rs1=rs1, imm=imm)]

        if mnem == "fence":
            return [encode("fence", imm=0x0FF)]
        if mnem == "fence.i":
            return [encode("fence.i", imm=0)]
        if mnem == "ecall":
            return [0x00000073]
        if mnem == "ebreak":
            return [0x00100073]

        raise AsmError("unsupported instruction %r" % mnem)

    def branch_b(self, op, rs1, rs2, target, lookup, pc):
        off = evaluate(target, lookup) - pc
        chk(off, -4096, 4094, "branch offset")
        if off & 1:
            raise AsmError("branch target is not 2-byte aligned")
        return [encode(op, rs1=rs1, rs2=rs2, imm=off)]

    def branch_j(self, rd, target, lookup, pc):
        off = evaluate(target, lookup) - pc
        chk(off, -(1 << 20), (1 << 20) - 2, "jump offset")
        if off & 1:
            raise AsmError("jump target is not 2-byte aligned")
        return [encode("jal", rd=rd, imm=off)]

    @staticmethod
    def hi_lo(v):
        lo = v & 0xFFF
        if lo & 0x800:
            lo -= 0x1000
        hi = (v - lo) >> 12
        return hi, lo

    def materialize(self, rd, value):
        v = value & MASK64
        sv = s64(v)
        low32 = v & 0xFFFFFFFF
        s32 = sext32(low32)
        if sv != s32 and v != low32:
            raise AsmError(
                "li/la: 0x%x does not fit in a sign-extended 32-bit value; "
                "load wide constants from .dword data or build them with "
                "lui/slli/or" % v)
        lo = sext(s32 & 0xFFF, 12)
        hi = (s32 - lo) >> 12
        return [encode("lui", rd=rd, imm=hi & 0xFFFFF),
                encode("addiw", rd=rd, rs1=rd, imm=lo)]


# ---------------------------------------------------------------------------
# Line handling
# ---------------------------------------------------------------------------

def strip_comment(text):
    out, in_str, i = [], False, 0
    while i < len(text):
        c = text[i]
        if c == '"' and (i == 0 or text[i - 1] != "\\"):
            in_str = not in_str
        if not in_str:
            if c in "#;":
                break
            if c == "/" and i + 1 < len(text) and text[i + 1] == "/":
                break
        out.append(c)
        i += 1
    return "".join(out)


def parse_labels(text):
    labels = []
    while True:
        m = re.match(r"\s*([A-Za-z_.$][\w.$]*|\d+)\s*:\s*", text)
        if not m:
            break
        labels.append(m.group(1))
        text = text[m.end():]
    return labels, text


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("source")
    ap.add_argument("-o", "--out", required=True, help="image file")
    ap.add_argument("-l", "--listing", help="listing file")
    ap.add_argument("-s", "--symbols", help="symbol file")
    args = ap.parse_args(argv)

    try:
        with open(args.source) as f:
            src = f.read()
        asm = Assembler()
        asm.collect(src)
        image, listing = asm.assemble()
    except AsmError as e:
        print("%s: %s" % (args.source, e), file=sys.stderr)
        return 1

    with open(args.out, "w") as f:
        for b in image:
            f.write("%02x\n" % b)

    if args.listing:
        with open(args.listing, "w") as f:
            for addr, word, text in listing:
                if word is not None:
                    f.write("%08x: %08x  %s\n" % (addr, word, text))
                else:
                    f.write("%08x: %s\n" % (addr, text))

    if args.symbols:
        with open(args.symbols, "w") as f:
            for name, addr in sorted(asm.syms.items(), key=lambda kv: kv[1]):
                f.write("%08x %s\n" % (addr, name))

    return 0


if __name__ == "__main__":
    sys.exit(main())
