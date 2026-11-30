"""RV64I instruction set definition.

This is the single source of truth for the encoding used by sw/asm.py,
sw/disasm.py and sw/emu.py.  sw/check_isa.py cross-checks a handful of
encodings against values produced by LLVM's RISC-V assembler and against the
RTL decoder's view of the ISA.
"""

MASK64 = (1 << 64) - 1
MASK32 = (1 << 32) - 1

# ---------------------------------------------------------------------------
# Registers
# ---------------------------------------------------------------------------
ABI_NAMES = [
    "zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2",
    "s0", "s1", "a0", "a1", "a2", "a3", "a4", "a5",
    "a6", "a7", "s2", "s3", "s4", "s5", "s6", "s7",
    "s8", "s9", "s10", "s11", "t3", "t4", "t5", "t6",
]

REGS = {"x%d" % i: i for i in range(32)}
REGS.update({name: i for i, name in enumerate(ABI_NAMES)})
REGS["fp"] = 8  # s0 has two names

# ---------------------------------------------------------------------------
# Instruction formats
# ---------------------------------------------------------------------------
FMT_R = "R"
FMT_I = "I"
FMT_S = "S"
FMT_B = "B"
FMT_U = "U"
FMT_J = "J"
FMT_N = "N"   # no operands / special

# mnemonic -> (format, opcode, funct3, funct7, shift_bits)
# shift_bits is non-zero for the shift-immediate forms, where the immediate
# field is a zero-extended shift amount instead of a sign-extended value.
INSTR = {
    "lui":    (FMT_U, 0x37, 0, 0x00, 0),
    "auipc":  (FMT_U, 0x17, 0, 0x00, 0),

    "jal":    (FMT_J, 0x6F, 0, 0x00, 0),
    "jalr":   (FMT_I, 0x67, 0, 0x00, 0),

    "beq":    (FMT_B, 0x63, 0b000, 0x00, 0),
    "bne":    (FMT_B, 0x63, 0b001, 0x00, 0),
    "blt":    (FMT_B, 0x63, 0b100, 0x00, 0),
    "bge":    (FMT_B, 0x63, 0b101, 0x00, 0),
    "bltu":   (FMT_B, 0x63, 0b110, 0x00, 0),
    "bgeu":   (FMT_B, 0x63, 0b111, 0x00, 0),

    "lb":     (FMT_I, 0x03, 0b000, 0x00, 0),
    "lh":     (FMT_I, 0x03, 0b001, 0x00, 0),
    "lw":     (FMT_I, 0x03, 0b010, 0x00, 0),
    "ld":     (FMT_I, 0x03, 0b011, 0x00, 0),
    "lbu":    (FMT_I, 0x03, 0b100, 0x00, 0),
    "lhu":    (FMT_I, 0x03, 0b101, 0x00, 0),
    "lwu":    (FMT_I, 0x03, 0b110, 0x00, 0),

    "sb":     (FMT_S, 0x23, 0b000, 0x00, 0),
    "sh":     (FMT_S, 0x23, 0b001, 0x00, 0),
    "sw":     (FMT_S, 0x23, 0b010, 0x00, 0),
    "sd":     (FMT_S, 0x23, 0b011, 0x00, 0),

    "addi":   (FMT_I, 0x13, 0b000, 0x00, 0),
    "slti":   (FMT_I, 0x13, 0b010, 0x00, 0),
    "sltiu":  (FMT_I, 0x13, 0b011, 0x00, 0),
    "xori":   (FMT_I, 0x13, 0b100, 0x00, 0),
    "ori":    (FMT_I, 0x13, 0b110, 0x00, 0),
    "andi":   (FMT_I, 0x13, 0b111, 0x00, 0),
    "slli":   (FMT_I, 0x13, 0b001, 0x00, 6),
    "srli":   (FMT_I, 0x13, 0b101, 0x00, 6),
    "srai":   (FMT_I, 0x13, 0b101, 0x20, 6),

    "add":    (FMT_R, 0x33, 0b000, 0x00, 0),
    "sub":    (FMT_R, 0x33, 0b000, 0x20, 0),
    "sll":    (FMT_R, 0x33, 0b001, 0x00, 0),
    "slt":    (FMT_R, 0x33, 0b010, 0x00, 0),
    "sltu":   (FMT_R, 0x33, 0b011, 0x00, 0),
    "xor":    (FMT_R, 0x33, 0b100, 0x00, 0),
    "srl":    (FMT_R, 0x33, 0b101, 0x00, 0),
    "sra":    (FMT_R, 0x33, 0b101, 0x20, 0),
    "or":     (FMT_R, 0x33, 0b110, 0x00, 0),
    "and":    (FMT_R, 0x33, 0b111, 0x00, 0),

    "addiw":  (FMT_I, 0x1B, 0b000, 0x00, 0),
    "slliw":  (FMT_I, 0x1B, 0b001, 0x00, 5),
    "srliw":  (FMT_I, 0x1B, 0b101, 0x00, 5),
    "sraiw":  (FMT_I, 0x1B, 0b101, 0x20, 5),

    "addw":   (FMT_R, 0x3B, 0b000, 0x00, 0),
    "subw":   (FMT_R, 0x3B, 0b000, 0x20, 0),
    "sllw":   (FMT_R, 0x3B, 0b001, 0x00, 0),
    "srlw":   (FMT_R, 0x3B, 0b101, 0x00, 0),
    "sraw":   (FMT_R, 0x3B, 0b101, 0x20, 0),

    "fence":  (FMT_I, 0x0F, 0b000, 0x00, 0),
    "fence.i": (FMT_I, 0x0F, 0b001, 0x00, 0),
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def sext(value, bits):
    """Sign-extend the low `bits` bits of value."""
    m = 1 << (bits - 1)
    value &= (1 << bits) - 1
    return (value ^ m) - m


def sext32(value):
    return sext(value, 32)


def s64(value):
    """Interpret a 64-bit unsigned value as a signed integer."""
    return sext(value, 64)


def u64(value):
    return value & MASK64


def parse_reg(tok):
    tok = tok.strip()
    if tok not in REGS:
        raise ValueError("unknown register %r" % tok)
    return REGS[tok]


def encode(name, rd=0, rs1=0, rs2=0, imm=0):
    """Encode one real instruction word (pseudo-ops are expanded by asm.py)."""
    fmt, opc, f3, f7, sh = INSTR[name]

    if fmt == FMT_R:
        w = opc | (rd << 7) | (f3 << 12) | (rs1 << 15) | (rs2 << 20) | (f7 << 25)
    elif fmt == FMT_I:
        if sh == 6:
            w = opc | (rd << 7) | (f3 << 12) | (rs1 << 15) | \
                (f7 << 25) | ((imm & 0x3F) << 20)
        elif sh == 5:
            w = opc | (rd << 7) | (f3 << 12) | (rs1 << 15) | \
                (f7 << 25) | ((imm & 0x1F) << 20)
        else:
            w = opc | (rd << 7) | (f3 << 12) | (rs1 << 15) | \
                ((imm & 0xFFF) << 20)
    elif fmt == FMT_S:
        w = opc | ((imm & 0x1F) << 7) | (f3 << 12) | (rs1 << 15) | \
            (rs2 << 20) | (((imm >> 5) & 0x7F) << 25)
    elif fmt == FMT_B:
        w = opc | (((imm >> 11) & 1) << 7) | (((imm >> 1) & 0xF) << 8) | \
            (f3 << 12) | (rs1 << 15) | (rs2 << 20) | \
            (((imm >> 5) & 0x3F) << 25) | (((imm >> 12) & 1) << 31)
    elif fmt == FMT_U:
        w = opc | (rd << 7) | ((imm & 0xFFFFF) << 12)
    elif fmt == FMT_J:
        w = opc | (rd << 7) | (((imm >> 12) & 0xFF) << 12) | \
            (((imm >> 11) & 1) << 20) | (((imm >> 1) & 0x3FF) << 21) | \
            (((imm >> 20) & 1) << 31)
    else:
        w = opc | (imm << 20)

    return w & MASK32


# ---------------------------------------------------------------------------
# Decoder (used by the emulator and the disassembler)
# ---------------------------------------------------------------------------
_BRANCH_BY_F3 = {0b000: "beq", 0b001: "bne", 0b100: "blt",
                 0b101: "bge", 0b110: "bltu", 0b111: "bgeu"}
_LOAD_BY_F3 = {0: "lb", 1: "lh", 2: "lw", 3: "ld",
               4: "lbu", 5: "lhu", 6: "lwu"}
_STORE_BY_F3 = {0: "sb", 1: "sh", 2: "sw", 3: "sd"}
_OPIMM_BY_F3 = {0: "addi", 2: "slti", 3: "sltiu", 4: "xori",
                6: "ori", 7: "andi"}
_OP_BY_F3 = {0: "add", 1: "sll", 2: "slt", 3: "sltu", 4: "xor",
             6: "or", 7: "and"}


def decode(word):
    """Decode a 32-bit word.

    Returns a dict with name/rd/rs1/rs2/imm (imm is a signed Python int, or
    an unsigned shift amount for shift instructions), or None if unknown.
    """
    w = word & MASK32
    opc = w & 0x7F
    rd = (w >> 7) & 0x1F
    f3 = (w >> 12) & 0x7
    rs1 = (w >> 15) & 0x1F
    rs2 = (w >> 20) & 0x1F

    d = dict(word=w, rd=rd, rs1=rs1, rs2=rs2, imm=0)

    if opc == 0x37:
        d.update(name="lui", imm=sext32(((w >> 12) & 0xFFFFF) << 12))
    elif opc == 0x17:
        d.update(name="auipc", imm=sext32(((w >> 12) & 0xFFFFF) << 12))
    elif opc == 0x6F:
        imm = (((w >> 31) & 1) << 20) | (((w >> 12) & 0xFF) << 12) | \
              (((w >> 20) & 1) << 11) | (((w >> 21) & 0x3FF) << 1)
        d.update(name="jal", imm=sext(imm, 21))
    elif opc == 0x67:
        if f3 != 0:
            return None
        d.update(name="jalr", imm=sext((w >> 20) & 0xFFF, 12))
    elif opc == 0x63:
        name = _BRANCH_BY_F3.get(f3)
        if name is None:
            return None
        imm = (((w >> 31) & 1) << 12) | (((w >> 7) & 1) << 11) | \
              (((w >> 25) & 0x3F) << 5) | (((w >> 8) & 0xF) << 1)
        d.update(name=name, imm=sext(imm, 13))
    elif opc == 0x03:
        name = _LOAD_BY_F3.get(f3)
        if name is None:
            return None
        d.update(name=name, imm=sext((w >> 20) & 0xFFF, 12))
    elif opc == 0x23:
        name = _STORE_BY_F3.get(f3)
        if name is None:
            return None
        imm = (((w >> 25) & 0x7F) << 5) | ((w >> 7) & 0x1F)
        d.update(name=name, imm=sext(imm, 12))
    elif opc == 0x13:
        if f3 == 0b001:
            d.update(name="slli", imm=(w >> 20) & 0x3F)
        elif f3 == 0b101:
            d.update(name="srai" if ((w >> 30) & 1) else "srli",
                     imm=(w >> 20) & 0x3F)
        else:
            name = _OPIMM_BY_F3.get(f3)
            if name is None:
                return None
            d.update(name=name, imm=sext((w >> 20) & 0xFFF, 12))
    elif opc == 0x33:
        if f3 == 0b000:
            d.update(name="sub" if ((w >> 30) & 1) else "add")
        elif f3 == 0b101:
            d.update(name="sra" if ((w >> 30) & 1) else "srl")
        else:
            name = _OP_BY_F3.get(f3)
            if name is None:
                return None
            d.update(name=name)
    elif opc == 0x1B:
        if f3 == 0b000:
            d.update(name="addiw", imm=sext((w >> 20) & 0xFFF, 12))
        elif f3 == 0b001:
            d.update(name="slliw", imm=(w >> 20) & 0x1F)
        elif f3 == 0b101:
            d.update(name="sraiw" if ((w >> 30) & 1) else "srliw",
                     imm=(w >> 20) & 0x1F)
        else:
            return None
    elif opc == 0x3B:
        if f3 == 0b000:
            d.update(name="subw" if ((w >> 30) & 1) else "addw")
        elif f3 == 0b001:
            d.update(name="sllw")
        elif f3 == 0b101:
            d.update(name="sraw" if ((w >> 30) & 1) else "srlw")
        else:
            return None
    elif opc == 0x0F:
        if f3 == 0b000:
            d.update(name="fence", imm=sext((w >> 20) & 0xFFF, 12))
        elif f3 == 0b001:
            d.update(name="fence.i", imm=sext((w >> 20) & 0xFFF, 12))
        else:
            return None
    elif opc == 0x73:
        if f3 != 0:
            return None
        imm = (w >> 20) & 0xFFF
        if imm == 0:
            d.update(name="ecall")
        elif imm == 1:
            d.update(name="ebreak")
        else:
            return None
    else:
        return None

    return d


def reg_name(i):
    return "x%d" % i if i != 0 else "zero"
