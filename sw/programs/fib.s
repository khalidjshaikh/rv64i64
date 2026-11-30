# fib -- iterative Fibonacci, first 32-bit and then 64-bit.
#
# The second and third loops run long enough to exercise branch/forwarding
# behaviour in a tight loop, and the 64-bit case (fib(90)) only fits in a
# 64-bit register.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    # ---- fib(30) = 832040 in registers --------------------------------
    li    t0, 0                     # f(n)
    li    t1, 1                     # f(n+1)
    li    t2, 30
    li    t3, 0
1:  beq   t3, t2, 2f
    add   t4, t0, t1
    mv    t0, t1
    mv    t1, t4
    addi  t3, t3, 1
    j     1b
2:  li    a1, 832040
    mv    a2, t0
    jal   ra, check

    # ---- fib(90) = 2880067194370816120 --------------------------------
    li    t0, 0
    li    t1, 1
    li    t2, 90
    li    t3, 0
3:  beq   t3, t2, 4f
    add   t4, t0, t1
    mv    t0, t1
    mv    t1, t4
    addi  t3, t3, 1
    j     3b
4:  la    t5, E_FIB90
    ld    a1, 0(t5)
    mv    a2, t0
    jal   ra, check

    # ---- same computation through memory ------------------------------
    la    s1, STATE
    sd    x0, 0(s1)                 # f(n)
    li    t0, 1
    sd    t0, 8(s1)                 # f(n+1)
    li    t3, 0
5:  li    t2, 90
    beq   t3, t2, 6f
    ld    t0, 0(s1)
    ld    t1, 8(s1)
    add   t4, t0, t1
    sd    t1, 0(s1)
    sd    t4, 8(s1)
    addi  t3, t3, 1
    j     5b
6:  ld    a2, 0(s1)
    la    t0, E_FIB90
    ld    a1, 0(t0)
    jal   ra, check

    # ---- fib(1) and fib(2) boundary values ----------------------------
    li    t0, 0
    li    t1, 1
    li    t3, 0
    li    t2, 1
7:  beq   t3, t2, 8f
    add   t4, t0, t1
    mv    t0, t1
    mv    t1, t4
    addi  t3, t3, 1
    j     7b
8:  li    a1, 1
    mv    a2, t0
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
STATE:
    .zero 16
E_FIB90:
    .dword 2880067194370816120
