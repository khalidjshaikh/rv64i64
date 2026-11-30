# branch -- every conditional branch, taken and not taken, forward and back.
#
# Several tests also check that the instruction in the branch delay shadow is
# squashed, which is what catches a broken flush in the pipeline.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    # ---- beq, taken forward; the skipped add must not execute -----------
    li    s1, 0
    beq   x0, x0, 1f
    addi  s1, s1, 100
1:  addi  s1, s1, 1
    li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- beq, not taken --------------------------------------------------
    li    s1, 0
    li    t0, 1
    beq   t0, x0, 2f
    addi  s1, s1, 1
2:  li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bne, not taken --------------------------------------------------
    li    s1, 0
    bne   x0, x0, 3f
    addi  s1, s1, 1
3:  li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bne, taken ------------------------------------------------------
    li    t0, -1
    li    t1, 1
    li    s1, 0
    bne   t0, t1, 4f
    j     5f
4:  addi  s1, s1, 1
5:  li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- blt, signed -1 < 1 ---------------------------------------------
    li    s1, 0
    blt   t0, t1, 6f
    j     7f
6:  addi  s1, s1, 1
7:  li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- blt, not taken: 1 < -1 is false --------------------------------
    li    s1, 0
    blt   t1, t0, 8f
    addi  s1, s1, 1
8:  li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bge, taken: 1 >= -1 --------------------------------------------
    li    s1, 0
    bge   t1, t0, 9f
    j     10f
9:  addi  s1, s1, 1
10: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bge, not taken: -1 >= 1 is false -------------------------------
    li    s1, 0
    bge   t0, t1, 11f
    addi  s1, s1, 1
11: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bltu, taken: 1 < 0xffff_ffff_ffff_ffff -------------------------
    li    s1, 0
    bltu  t1, t0, 12f
    j     13f
12: addi  s1, s1, 1
13: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bltu, not taken: huge < 1 is false -----------------------------
    li    s1, 0
    bltu  t0, t1, 14f
    addi  s1, s1, 1
14: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bgeu, taken: huge >= 1 -----------------------------------------
    li    s1, 0
    bgeu  t0, t1, 15f
    j     16f
15: addi  s1, s1, 1
16: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- bgeu, not taken: 1 >= huge is false ----------------------------
    li    s1, 0
    bgeu  t1, t0, 17f
    addi  s1, s1, 1
17: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- backward loop: sum 1..10 --------------------------------------
    li    s2, 0
    li    t0, 10
18: add   s2, s2, t0
    addi  t0, t0, -1
    bnez  t0, 18b
    li    a1, 55
    mv    a2, s2
    jal   ra, check

    # ---- longer backward loop with a 64-bit accumulator ----------------
    li    s2, 0
    li    t0, 1000
19: add   s2, s2, t0
    addi  t0, t0, -1
    bnez  t0, 19b
    li    a1, 500500
    mv    a2, s2
    jal   ra, check

    # ---- condition depends on a load (load-use + branch) ---------------
    la    t0, BV
    ld    t1, 0(t0)                  # 42
    li    t2, 42
    li    s1, 0
    beq   t1, t2, 20f
    j     21f
20: addi  s1, s1, 1
21: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- condition depends on two back-to-back ALU results ------------
    li    t0, 5
    addi  t1, t0, -5                 # 0, forwarded
    addi  t2, t0, -4                 # 1, forwarded
    li    s1, 0
    blt   t1, t2, 22f
    j     23f
22: addi  s1, s1, 1
23: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- two taken branches in a row: the first flushes the second ----
    li    s1, 0
    beq   x0, x0, 24f
    beq   x0, x0, 25f
24: addi  s1, s1, 1
25: li    a1, 1
    mv    a2, s1
    jal   ra, check

    # ---- branch to the immediately following instruction ---------------
    li    s1, 0
    beq   x0, x0, 26f
26: addi  s1, s1, 1
    li    a1, 1
    mv    a2, s1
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
BV:
    .dword 42
