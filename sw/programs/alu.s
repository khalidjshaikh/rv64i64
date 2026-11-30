# alu -- RV64I arithmetic, logic, shifts, comparisons and *W forms.
#
# Every result is checked against an independently computed expectation or a
# value from the .data section.  a0 counts failures, s9 accumulates a checksum
# so the console log is also compared against the reference emulator.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    la    t0, C1
    ld    s1, 0(t0)                 # 0x0123456789abcdef
    la    t0, C2
    ld    s2, 0(t0)                 # 0xfedcba9876543210

    # ---- 64-bit add / sub -------------------------------------------------
    add   a2, s1, s2
    li    a1, -1                    # c1 + c2 == 0xffff_ffff_ffff_ffff
    jal   ra, check

    add   a2, s1, s1
    la    t0, E_ADD2
    ld    a1, 0(t0)
    jal   ra, check

    sub   t1, s1, s2
    add   a2, t1, s2
    mv    a1, s1                    # (a - b) + b == a
    jal   ra, check

    sub   a2, s1, s2
    la    t0, E_SUB
    ld    a1, 0(t0)
    jal   ra, check

    # ---- logic ------------------------------------------------------------
    xor   a2, s1, s2
    xor   a2, a2, s2
    mv    a1, s1                    # (a ^ b) ^ b == a
    jal   ra, check

    or    t1, s1, s2
    and   a2, t1, s2
    mv    a1, s2                    # (a | b) & b == b
    jal   ra, check

    and   t1, s1, s2
    or    a2, t1, s2
    mv    a1, s2                    # (a & b) | b == b
    jal   ra, check

    xori  t1, s1, -1
    xori  a2, t1, -1
    mv    a1, s1                    # double complement
    jal   ra, check

    andi  a2, s1, 0xff
    li    a1, 0xef
    jal   ra, check

    ori   a2, x0, -1
    li    a1, -1
    jal   ra, check

    xori  a2, x0, 0x7ff
    li    a1, 0x7ff
    jal   ra, check

    # ---- immediates and sign extension -----------------------------------
    addi  a2, x0, -2048
    li    a1, -2048
    jal   ra, check

    addi  a2, x0, 2047
    li    a1, 2047
    jal   ra, check

    addi  a2, x0, 0
    li    a1, 0
    jal   ra, check

    lui   t0, 0xfffff               # 0xffff_ffff_ffff_f000
    li    a1, -4096
    mv    a2, t0
    jal   ra, check

    lui   t0, 0x12345
    li    a1, 0x12345000
    mv    a2, t0
    jal   ra, check

    auipc t0, 0
    auipc t1, 0
    sub   a2, t1, t0                # consecutive auipc differ by 4
    li    a1, 4
    jal   ra, check

    # ---- comparisons ------------------------------------------------------
    slti  a2, x0, -1                # 0 < -1 ? no
    li    a1, 0
    jal   ra, check

    sltiu a2, x0, -1                # 0 < 0xffff..ff ? yes
    li    a1, 1
    jal   ra, check

    sltiu a2, x0, 0                 # 0 < 0 ? no
    li    a1, 0
    jal   ra, check

    slt   a2, s1, x0                # c1 positive
    li    a1, 0
    jal   ra, check

    slt   a2, s2, x0                # c2 negative
    li    a1, 1
    jal   ra, check

    sltu  a2, s1, s2                # small < huge unsigned
    li    a1, 1
    jal   ra, check

    sltu  a2, s2, s1
    li    a1, 0
    jal   ra, check

    slt   a2, s2, s1                # -1... < positive signed
    li    a1, 1
    jal   ra, check

    # ---- 64-bit shifts ----------------------------------------------------
    li    t0, 0x1234
    slli  t1, t0, 20
    srli  a2, t1, 20
    mv    a1, t0
    jal   ra, check

    li    t0, -256
    srai  a2, t0, 4
    li    a1, -16
    jal   ra, check

    srli  a2, t0, 4                 # 0x0fff_ffff_ffff_fff0
    la    t1, E_SRLI_NEG
    ld    a1, 0(t1)
    jal   ra, check

    li    t0, 1
    slli  t1, t0, 63
    srai  a2, t1, 63
    li    a1, -1
    jal   ra, check

    srli  a2, t1, 63
    li    a1, 1
    jal   ra, check

    slli  a2, t1, 0                 # shift by zero
    la    t2, E_BIG
    ld    a1, 0(t2)
    jal   ra, check

    li    t0, 5
    li    t1, 60
    sll   a2, t0, t1                # 5 << 60
    la    t2, E_SLL60
    ld    a1, 0(t2)
    jal   ra, check

    li    t1, 63
    li    t0, -1
    sra   a2, t0, t1                # arithmetic shift by 63
    li    a1, -1
    jal   ra, check

    srl   a2, t0, t1                # logical shift by 63
    li    a1, 1
    jal   ra, check

    # ---- *W (32-bit) forms ------------------------------------------------
    addiw a2, x0, -1
    li    a1, -1
    jal   ra, check

    li    t0, 0x7fffffff
    addiw a2, t0, 1                 # 0x8000_0000 -> sign extended
    li    a1, 0x80000000
    jal   ra, check

    addw  a2, s1, s2                # low32 = 0x89abcdef + 0x76543210
    li    a1, -1
    jal   ra, check

    subw  a2, s1, s1
    li    a1, 0
    jal   ra, check

    li    t0, -1
    sraw  a2, t0, t0                # -1 >> 31 (low 5 bits)
    li    a1, -1
    jal   ra, check

    srliw a2, t0, 1                 # 0x7fff_ffff, zero extended low half
    li    a1, 0x7fffffff
    jal   ra, check

    sllw  a2, t0, t0                # 0xffff_ffff << 31
    li    a1, 0x80000000
    jal   ra, check

    sraiw a2, t0, 31
    li    a1, -1
    jal   ra, check

    slliw a2, t0, 31
    li    a1, 0x80000000
    jal   ra, check

    # x0 is immutable
    addi  x0, x0, 5
    mv    a2, x0
    li    a1, 0
    jal   ra, check

    # fences are architectural no-ops here
    fence
    fence.i
    li    a2, 7
    li    a1, 7
    jal   ra, check

epilogue:
    sd    a0, 0(s10)
    sd    s9, 0(s11)
    sd    a0, 8(s11)
    ecall

# ---------------------------------------------------------------------------
# check: a0 += (a1 != a2); s9 ^= a2.  Mismatches are printed as two dwords
# (expected, then actual) before the run continues.
# ---------------------------------------------------------------------------
check:
    xor   s9, s9, a2
    beq   a1, a2, 1f
    addi  a0, a0, 1
    sd    a1, 0(s11)
    sd    a2, 0(s11)
1:
    ret

# ---------------------------------------------------------------------------
# Data
# ---------------------------------------------------------------------------
.org 0x2000
C1:
    .dword 0x0123456789abcdef
C2:
    .dword 0xfedcba9876543210
E_ADD2:
    .dword 0x02468acf13579bde
E_SUB:
    .dword 0x02468acf13579bdf
E_SRLI_NEG:
    .dword 0x0ffffffffffffff0
E_SLL60:
    .dword 0x5000000000000000
E_BIG:
    .dword 0x8000000000000000
