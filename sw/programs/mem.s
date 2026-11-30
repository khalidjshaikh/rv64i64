# mem -- loads, stores, sign/zero extension, byte enables, unaligned access.
#
# Uses several zero-filled buffers in the data section so that partial stores
# are easy to observe.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    la    s1, BUF

    # ---- every width, with an all-ones dword -----------------------------
    li    t0, -1
    sd    t0, 0(s1)

    lb    a2, 0(s1)
    li    a1, -1
    jal   ra, check

    lbu   a2, 0(s1)
    la    t2, E_FF
    ld    a1, 0(t2)
    jal   ra, check

    lh    a2, 0(s1)
    li    a1, -1
    jal   ra, check

    lhu   a2, 0(s1)
    la    t2, E_FFFF
    ld    a1, 0(t2)
    jal   ra, check

    lw    a2, 0(s1)
    li    a1, -1
    jal   ra, check

    lwu   a2, 0(s1)
    la    t2, E_FFFFFFFF
    ld    a1, 0(t2)
    jal   ra, check

    ld    a2, 0(s1)
    li    a1, -1
    jal   ra, check

    # ---- sign extension of the narrow widths -----------------------------
    la    s1, BUF2
    li    t0, 0x80
    sb    t0, 0(s1)
    lb    a2, 0(s1)
    li    a1, -128
    jal   ra, check
    lbu   a2, 0(s1)
    la    t2, E_80
    ld    a1, 0(t2)
    jal   ra, check

    li    t0, 0x8000
    sh    t0, 2(s1)
    lh    a2, 2(s1)
    li    a1, -32768
    jal   ra, check
    lhu   a2, 2(s1)
    la    t2, E_8000
    ld    a1, 0(t2)
    jal   ra, check

    li    t0, 0x80000000             # li sign-extends, sw keeps low 32 bits
    sw    t0, 4(s1)
    lw    a2, 4(s1)
    li    a1, 0x80000000
    jal   ra, check
    lwu   a2, 4(s1)
    la    t2, E_80000000
    ld    a1, 0(t2)
    jal   ra, check

    # ---- byte enables: partial stores leave the rest alone ---------------
    la    s1, BUF3
    li    t0, -1
    sw    t0, 0(s1)
    ld    a2, 0(s1)                  # 0x00000000ffffffff
    la    t2, E_FFFFFFFF
    ld    a1, 0(t2)
    jal   ra, check

    sd    x0, 0(s1)
    sh    t0, 0(s1)
    ld    a2, 0(s1)                  # 0x000000000000ffff
    la    t2, E_FFFF
    ld    a1, 0(t2)
    jal   ra, check

    sd    x0, 0(s1)
    sb    t0, 0(s1)
    ld    a2, 0(s1)                  # 0x00000000000000ff
    la    t2, E_FF
    ld    a1, 0(t2)
    jal   ra, check

    # ---- assembling a dword from bytes -----------------------------------
    la    s1, BUF3
    li    t0, 0x01
    sb    t0, 0(s1)
    li    t0, 0x02
    sb    t0, 1(s1)
    li    t0, 0x03
    sb    t0, 2(s1)
    li    t0, 0x04
    sb    t0, 3(s1)
    li    t0, 0x05
    sb    t0, 4(s1)
    li    t0, 0x06
    sb    t0, 5(s1)
    li    t0, 0x07
    sb    t0, 6(s1)
    li    t0, 0x08
    sb    t0, 7(s1)
    ld    a2, 0(s1)
    la    t2, E_LE
    ld    a1, 0(t2)
    jal   ra, check

    # ---- overlapping store ----------------------------------------------
    la    s1, BUF3
    li    t0, -1
    sd    t0, 0(s1)
    li    t0, 0xaa
    sb    t0, 2(s1)
    ld    a2, 0(s1)
    la    t2, E_OVER
    ld    a1, 0(t2)
    jal   ra, check

    # ---- unaligned dword, word, half and byte ---------------------------
    la    s1, BUF3
    la    t0, E_U
    ld    t1, 0(t0)                  # 0x1122334455667788
    sd    t1, 3(s1)
    ld    a2, 3(s1)
    mv    a1, t1
    jal   ra, check

    lw    a2, 3(s1)
    li    a1, 0x55667788
    jal   ra, check

    lh    a2, 3(s1)
    li    a1, 0x7788
    jal   ra, check

    lb    a2, 3(s1)
    li    a1, -120
    jal   ra, check

    # ---- store then immediately load the same address -------------------
    la    s1, BUF
    li    t0, 0x1234
    sd    t0, 8(s1)
    ld    a2, 8(s1)
    li    a1, 0x1234
    jal   ra, check

    # ---- negative offset addressing -------------------------------------
    la    s1, BUF
    addi  s1, s1, 32
    li    t0, 0xabc
    sd    t0, -8(s1)
    ld    a2, -8(s1)
    li    a1, 0xabc
    jal   ra, check

    # ---- reading the console port returns zero --------------------------
    ld    a2, 0(s11)
    li    a1, 0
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

# ---------------------------------------------------------------------------
.org 0x2000
BUF:
    .zero 64
BUF2:
    .zero 16
BUF3:
    .zero 32
E_FF:
    .dword 0x00000000000000ff
E_FFFF:
    .dword 0x000000000000ffff
E_FFFFFFFF:
    .dword 0x00000000ffffffff
E_80:
    .dword 0x0000000000000080
E_8000:
    .dword 0x0000000000008000
E_80000000:
    .dword 0x0000000080000000
E_LE:
    .dword 0x0807060504030201
E_OVER:
    .dword 0xffffffffffaaffff
E_U:
    .dword 0x1122334455667788
