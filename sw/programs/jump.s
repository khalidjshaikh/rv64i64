# jump -- JAL, JALR, link registers, nested calls, computed targets.
#
# Includes tests that the instruction shadowed by a taken jump is squashed and
# that JALR clears bit 0 of the computed target.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    # ---- JAL links pc+4 ------------------------------------------------
    li    s1, 0
    jal   ra, func_add5
after1:
    la    t0, after1
    mv    a2, ra
    mv    a1, t0
    jal   ra, check

    li    a1, 5
    mv    a2, s1
    jal   ra, check

    # ---- nested calls, return address saved in a callee-saved reg ------
    li    t3, 5
    jal   ra, f_outer
    li    a1, 30                     # (5 + 10) * 2
    mv    a2, t3
    jal   ra, check

    # ---- JALR to a label -----------------------------------------------
    li    s1, 0
    la    t0, jt1
    jalr  ra, 0(t0)
after2:
    li    a1, 100
    mv    a2, s1
    jal   ra, check
    j     cont2
jt1:
    addi  s1, s1, 100
    ret
cont2:

    # ---- JALR clears bit 0 of the target -------------------------------
    li    s1, 0
    la    t0, jt2
    addi  t0, t0, 1                  # odd address
    jalr  ra, 0(t0)
after3:
    li    a1, 7
    mv    a2, s1
    jal   ra, check
    j     cont3
jt2:
    addi  s1, s1, 7
    ret
cont3:

    # ---- JAL x0: no link, and the shadow instruction is squashed -------
    li    s2, 0
    j     3f
    addi  s2, s2, 100
3:  addi  s2, s2, 1
    li    a1, 1
    mv    a2, s2
    jal   ra, check

    # ---- JALR x0: shadow squashed --------------------------------------
    li    s2, 0
    la    t0, jt5
    jr    t0
    addi  s2, s2, 100
jt5:
    addi  s2, s2, 1
    li    a1, 1
    mv    a2, s2
    jal   ra, check

    # ---- jump target read from memory (load-use + jump) ----------------
    li    s1, 0
    la    t0, JPTR
    ld    t1, 0(t0)
    jalr  ra, 0(t1)
after4:
    li    a1, 9
    mv    a2, s1
    jal   ra, check
    j     cont4
jt3:
    addi  s1, s1, 9
    ret
cont4:

    # ---- call / ret pseudo-instructions --------------------------------
    li    t3, 0
    call  f_call
    li    a1, 11
    mv    a2, t3
    jal   ra, check

    # ---- JALR with a nonzero immediate offset --------------------------
    li    s1, 0
    la    t0, jt6
    addi  t0, t0, -8
    jalr  ra, 8(t0)                  # target = jt6
after5:
    li    a1, 13
    mv    a2, s1
    jal   ra, check
    j     cont5
jt6:
    addi  s1, s1, 13
    ret
cont5:

    # ---- link value visible immediately at the jump target -------------
    la    s5, 24f
    jal   ra, f_checkra
24: mv    a2, s4
    mv    a1, s5
    jal   ra, check
    j     26f
f_checkra:
    mv    s4, ra
    ret
26:

    # ---- aux: a jump target stored in memory ---------------------------
    j     epilogue

func_add5:
    addi  s1, s1, 5
    ret

f_outer:
    addi  t3, t3, 10
    mv    s3, ra
    jal   ra, f_inner
    mv    ra, s3
    ret

f_inner:
    add   t3, t3, t3
    ret

f_call:
    addi  t3, x0, 11
    ret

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
JPTR:
    .dword jt3
