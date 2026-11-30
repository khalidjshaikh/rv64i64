# smoke -- the smallest possible program.
#
# Exercises: li (lui+addiw), addi, add, sd, the memory-mapped console, and
# ECALL termination.  Passing this means fetch/decode/execute/memory/ECALL all
# work end to end.

.equ OUT, -16
.equ RES, 0x3000

.text
_start:
    li    s11, OUT
    li    s10, RES

    li    a0, 0
    addi  t0, x0, 1
    add   t0, t0, t0          # 2

    sd    a0, 0(s10)          # failure counter: 0
    sd    t0, 0(s11)          # console: 2
    ecall
