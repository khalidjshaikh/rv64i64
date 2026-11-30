# wide -- operations that only make sense on a 64-bit machine.
#
# 64-bit multiply by shift-add, bit reversal, population count, rotate,
# signed/unsigned comparisons at the 2^63 boundary, and the 32-bit
# truncation/extension rules of lw / lwu.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    # ---- 64x64 -> low 64 multiply by shift-add ------------------------
    la    t0, WA
    ld    s1, 0(t0)
    la    t0, WB
    ld    s2, 0(t0)
    li    s3, 0
    li    t0, 64
1:  beqz  t0, 2f
    andi  t1, s2, 1
    beqz  t1, 3f
    add   s3, s3, s1
3:  slli  s1, s1, 1
    srli  s2, s2, 1
    addi  t0, t0, -1
    j     1b
2:  la    t0, E_PROD
    ld    a1, 0(t0)
    mv    a2, s3
    jal   ra, check

    # ---- reverse all 64 bits ------------------------------------------
    la    t0, WA
    ld    s1, 0(t0)
    li    s3, 0
    li    t0, 64
4:  beqz  t0, 5f
    andi  t1, s1, 1
    slli  s3, s3, 1
    or    s3, s3, t1
    srli  s1, s1, 1
    addi  t0, t0, -1
    j     4b
5:  la    t0, E_REV
    ld    a1, 0(t0)
    mv    a2, s3
    jal   ra, check

    # ---- population count ---------------------------------------------
    la    t0, WA
    ld    s1, 0(t0)
    li    s3, 0
    li    t0, 64
6:  beqz  t0, 7f
    andi  t1, s1, 1
    add   s3, s3, t1
    srli  s1, s1, 1
    addi  t0, t0, -1
    j     6b
7:  li    a1, 32
    mv    a2, s3
    jal   ra, check

    # ---- rotate left by 8 ---------------------------------------------
    la    t0, WA
    ld    s1, 0(t0)
    slli  a2, s1, 8
    srli  t1, s1, 56
    or    a2, a2, t1
    la    t0, E_ROT
    ld    a1, 0(t0)
    jal   ra, check

    # ---- signed vs unsigned at the 2^63 boundary ----------------------
    la    t0, WMIN
    ld    s1, 0(t0)                  # 0x8000_0000_0000_0000
    la    t0, WMAX
    ld    s2, 0(t0)                  # 0x7fff_ffff_ffff_ffff

    slt   a2, s1, s2                 # signed: min < max
    li    a1, 1
    jal   ra, check

    sltu  a2, s1, s2                 # unsigned: min > max
    li    a1, 0
    jal   ra, check

    sltu  a2, s2, s1
    li    a1, 1
    jal   ra, check

    addi  a2, s1, -1                 # wraps to WMAX
    mv    a1, s2
    jal   ra, check

    # ---- lw / lwu truncation of a 64-bit value ------------------------
    la    t0, WA
    ld    s1, 0(t0)
    la    t0, SCR
    sd    s1, 0(t0)

    lwu   a2, 0(t0)
    la    t1, E_LWU
    ld    a1, 0(t1)
    jal   ra, check

    lw    a2, 0(t0)
    li    a1, 0x89abcdef             # sign-extended 32-bit pattern
    jal   ra, check

    ld    a2, 0(t0)
    mv    a1, s1
    jal   ra, check

    # ---- 64-bit addition wraps mod 2^64 -------------------------------
    la    t0, WA
    ld    s1, 0(t0)
    la    t0, WB
    ld    s2, 0(t0)
    add   a2, s1, s2
    li    a1, -1
    jal   ra, check

    # ---- shift left drops the high bits -------------------------------
    li    t0, -1
    slli  a2, t0, 1
    li    a1, -2
    jal   ra, check

    # ---- shift that keeps only the low bit ----------------------------
    li    t0, 0x1235
    slli  t1, t0, 63
    srli  a2, t1, 63
    li    a1, 1
    jal   ra, check

    # ---- (x >> 32) << 32 clears the low half --------------------------
    la    t0, WA
    ld    s1, 0(t0)
    srli  t1, s1, 32
    slli  a2, t1, 32
    la    t0, E_HI
    ld    a1, 0(t0)
    jal   ra, check

epilogue:
    sd    a0, 0(s10)
    sd    s9, 0(s11)
    sd    a0, 8(s11)
    ecall

check:
    xor   s9, s9, a2
    beq   a1, a2, 1f
    addi  a0, a0, 1
    sd    a1, 0(s11)
    sd    a2, 0(s11)
1:
    ret

.org 0x2000
WA:
    .dword 0x0123456789abcdef
WB:
    .dword 0xfedcba9876543210
WMIN:
    .dword 0x8000000000000000
WMAX:
    .dword 0x7fffffffffffffff
SCR:
    .zero 8
E_PROD:
    .dword 0x2236d88fe5618cf0
E_REV:
    .dword 0xf7b3d591e6a2c480
E_ROT:
    .dword 0x23456789abcdef01
E_LWU:
    .dword 0x0000000089abcdef
E_HI:
    .dword 0x0123456700000000
