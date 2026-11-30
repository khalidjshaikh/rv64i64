# sort -- signed bubble sort of twelve 64-bit numbers.
#
# This is the "real program" test: nested loops, loads, stores, signed
# comparisons on values that cannot be sign-extended from 32 bits, and a final
# order + checksum verification.

.equ OUT, -16
.equ RES, 0x3000
.equ N, 12

.text
_start:
    li    s11, OUT
    li    s10, RES
    li    a0, 0
    li    s9, 0

    la    s1, ARR
    li    s2, N
    addi  s3, s2, -1                # passes left

outer:
    beqz  s3, done
    li    s4, 0                     # i
    mv    s5, s3                    # comparisons left
inner:
    beqz  s5, next
    slli  t0, s4, 3
    add   t0, t0, s1
    ld    t1, 0(t0)
    ld    t2, 8(t0)
    bge   t2, t1, noswap
    sd    t2, 0(t0)
    sd    t1, 8(t0)
noswap:
    addi  s4, s4, 1
    addi  s5, s5, -1
    j     inner
next:
    addi  s3, s3, -1
    j     outer
done:

    # ---- the array must be non-decreasing -----------------------------
    li    s4, 1
verify:
    li    t0, N
    beq   s4, t0, verified
    addi  t0, s4, -1
    slli  t0, t0, 3
    add   t0, t0, s1
    ld    t1, 0(t0)
    ld    t2, 8(t0)
    bge   t2, t1, vok
    addi  a0, a0, 1
vok:
    addi  s4, s4, 1
    j     verify
verified:

    # ---- xor checksum of the sorted array -----------------------------
    li    s4, 0
    li    s5, 0
sumloop:
    li    t0, N
    beq   s4, t0, sumdone
    slli  t0, s4, 3
    add   t0, t0, s1
    ld    t1, 0(t0)
    xor   s5, s5, t1
    addi  s4, s4, 1
    j     sumloop
sumdone:
    la    t0, E_XOR
    ld    a1, 0(t0)
    mv    a2, s5
    jal   ra, check

    # ---- spot-check the extremes --------------------------------------
    ld    a2, 0(s1)                 # first == 0x8000_0000_0000_0000
    la    t0, E_MIN
    ld    a1, 0(t0)
    jal   ra, check

    addi  t0, s1, 88                # last element
    ld    a2, 0(t0)                 # == 0x7fff_ffff_ffff_ffff
    la    t0, E_MAX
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
.align 3
ARR:
    .dword 5
    .dword -3
    .dword 0x7fffffffffffffff
    .dword -1
    .dword 100
    .dword 0x123456789abcdef0
    .dword -100
    .dword 42
    .dword 0x8000000000000000
    .dword 7
    .dword 0
    .dword -42
E_XOR:
    .dword 0xedcba9876543210b
E_MIN:
    .dword 0x8000000000000000
E_MAX:
    .dword 0x7fffffffffffffff
