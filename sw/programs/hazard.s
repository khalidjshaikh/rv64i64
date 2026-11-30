# hazard -- pipeline hazards and forwarding.
#
# Each test depends on a value that is still in flight when the instruction
# reaches EX/ID, so a broken forwarding path, the missing load-use stall or a
# missing write-back bypass shows up as a wrong result.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    la    s1, HDATA

    # ---- dependent ALU chain (EX/MEM forwarding) -----------------------
    li    t0, 1
    addi  t0, t0, 1
    addi  t0, t0, 1
    addi  t0, t0, 1
    addi  t0, t0, 1
    addi  t0, t0, 1
    li    a1, 6
    mv    a2, t0
    jal   ra, check

    # ---- both operands forwarded --------------------------------------
    li    t0, 10
    li    t1, 20
    add   a2, t0, t1
    li    a1, 30
    jal   ra, check

    # ---- forwarding distance 1, 2 and 3 -------------------------------
    li    t0, 7
    add   a2, t0, x0
    li    a1, 7
    jal   ra, check

    li    t0, 9
    nop
    add   a2, t0, x0
    li    a1, 9
    jal   ra, check

    li    t0, 11
    nop
    nop
    add   a2, t0, x0
    li    a1, 11
    jal   ra, check

    # ---- load-use with no gap -----------------------------------------
    ld    t0, 0(s1)                  # 111
    add   a2, t0, t0
    li    a1, 222
    jal   ra, check

    # ---- load-use with one gap ----------------------------------------
    ld    t0, 8(s1)                  # 5
    nop
    sub   a2, x0, t0
    li    a1, -5
    jal   ra, check

    # ---- load-use with two gaps (MEM/WB forwarding) -------------------
    ld    t0, 0(s1)                  # 111
    nop
    nop
    addi  a2, t0, 1
    li    a1, 112
    jal   ra, check

    # ---- load result is the store data ---------------------------------
    ld    t0, 16(s1)                 # 0x1122334455667788
    sd    t0, 32(s1)
    ld    a2, 32(s1)
    mv    a1, t0
    jal   ra, check

    # ---- ALU result is the store data, byte sized ----------------------
    li    t0, 0x55
    sb    t0, 48(s1)
    lbu   a2, 48(s1)
    li    a1, 0x55
    jal   ra, check

    # ---- WB -> ID bypass (three instructions later) --------------------
    li    t0, 42
    nop
    nop
    add   a2, t0, x0
    li    a1, 42
    jal   ra, check

    # ---- WB -> ID bypass for a load result ----------------------------
    ld    t0, 0(s1)                  # 111
    nop
    nop
    add   a2, t0, x0
    li    a1, 111
    jal   ra, check

    # ---- load result is a pointer, used twice -------------------------
    ld    s2, 24(s1)                 # HDATA+40
    ld    t0, 0(s2)                  # 0x77
    add   a2, t0, x0
    li    a1, 0x77
    jal   ra, check

    ld    s2, 24(s1)
    ld    a2, 0(s2)
    li    a1, 0x77
    jal   ra, check

    # ---- load result feeds a branch (stall then forward) --------------
    ld    t1, 0(s1)                  # 111
    li    t2, 111
    li    s4, 0
    beq   t1, t2, 1f
    j     2f
1:  addi  s4, s4, 1
2:  li    a1, 1
    mv    a2, s4
    jal   ra, check

    # ---- ALU result feeds consecutive branches ------------------------
    li    t0, 5
    addi  t1, t0, -5
    addi  t2, t0, -4
    li    s4, 0
    beq   t1, x0, 3f
    j     4f
3:  addi  s4, s4, 1
4:  blt   t1, t2, 5f
    j     6f
5:  addi  s4, s4, 1
6:  li    a1, 2
    mv    a2, s4
    jal   ra, check

    # ---- chained ALU -> store address -> load -------------------------
    la    t0, HDATA
    addi  t0, t0, 48
    li    t1, 0xab
    sb    t1, 0(t0)
    lbu   a2, 0(t0)
    li    a1, 0xab
    jal   ra, check

    # ---- x0 is never written ------------------------------------------
    addi  x0, x0, 5
    mv    a2, x0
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

.org 0x2000
.align 3
HDATA:
    .dword 111
    .dword 5
    .dword 0x1122334455667788
    .dword HDATA+40                  # pointer at +24
    .zero 8                          # scratch at +32
    .dword 0x77                      # +40
    .zero 8                          # scratch at +48
HDATA2:
    .dword HDATA+40
