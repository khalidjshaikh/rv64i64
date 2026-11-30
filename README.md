# rv64i64 — a 64-bit RISC-V CPU built with Yosys

`rv64i64` is a complete, hackable **RV64I** processor: synthesizable Verilog
RTL, an assembler, a reference emulator, a disassembler, a self-checking
simulation flow, an ISA conformance suite, a formal ALU proof, and Yosys
synthesis scripts.

It is a real 64-bit machine, not a toy: 64-bit registers and arithmetic,
five-stage pipelining with full forwarding and hazard detection, byte/half/
word/dword loads and stores (including unaligned ones), and nine example
programs that verify themselves and are cross-checked against an independent
golden model.

```
                    +-----------------------------------------------------+
                    |                        core                         |
   pc --> [ IF ] -->| [ ID ] --> [ EX ] --> [ MEM ] --> [ WB ]            |
          fetch     |  decode     ALU       data        register write    |
                    |  regfile    branch    memory                        |
                    |             resolve                                   |
                    +------+---------+---------+-------------+-------------+
                           |         |         |             |
                     forwarding  forwarding  unified RAM  console port
                     EX/MEM      MEM/WB                   0x...FFF0
```

## Quick start

Requirements: Yosys, Icarus Verilog and Python 3. Building a GDSII
additionally needs Docker.

```sh
brew install yosys icarus-verilog      # macOS
make all          # test + generic synthesis + formal proof
make test         # assemble, simulate, self-check and cross-check all programs
make synth        # generic Yosys synthesis of the SoC
make synth-core   # generic Yosys synthesis of the CPU core alone
make formal       # SAT equivalence proof of the ALU
make fuzz         # randomized RTL-vs-emulator differential testing
make synth-ecp5   # ECP5 technology mapping (optional, a couple of minutes)
make gds          # Sky130 GDSII via OpenLane 2 (optional, about an hour)
```

Run one program and look at its console output:

```sh
make run PROG=fib
# --- fib console ---
# 00000000000cb229
# --- result word ---
# failures = 0
```

Disassemble an image, or record waveforms:

```sh
make dis PROG=sort
python3 sw/disasm.py build/sort.hex -s 0x2000 -e 0x2040
make wave PROG=fib      # writes build/tb.vcd
```

## Architecture

| Property | Value |
|---|---|
| ISA | RV64I (base integer, 64-bit) |
| Pipeline | 5 stages, in-order, single issue |
| Branch resolution | EX (2-cycle redirect penalty) |
| Forwarding | EX/MEM → EX, MEM/WB → EX, WB → ID (register-file bypass) |
| Load-use hazard | one stall cycle |
| Registers | 32 × 64-bit, `x0` hardwired to zero |
| Address space | 16 KiB unified byte-addressed RAM (simulation default) |
| Loads/stores | LB/LH/LW/LD, LBU/LHU/LWU, SB/SH/SW/SD, unaligned OK |
| Console | store to `0xFFFF_FFFF_FFFF_FFF0` |
| Termination | `ECALL` / `EBREAK` |

### Pipeline

```
  IF      ID              EX                      MEM             WB
  ----    --------------  ----------------------  --------------  -------------
  pc      decode          operand forwarding       data memory     write-back
  imem    regfile read    ALU / branch compare     MMIO decode     mux
          immgen          jump target                              regfile write
          hazard detect
```

| Hazard | Handling |
|---|---|
| ALU result needed 1 instr later | forward from EX/MEM |
| ALU result needed 2 instr later | forward from MEM/WB |
| value written 3 instr later | register-file write-through bypass |
| load result needed immediately | one-cycle stall, then forward from MEM/WB |
| store data from a just-loaded value | load-use stall + forwarding |
| taken branch/jump | flush IF/ID and ID/EX in EX |
| `ECALL` | stop fetching in EX, retire in WB |

Because branches resolve in EX, the two instructions behind a taken branch are
squashed. The tests explicitly check that those shadow instructions do **not**
produce side effects.

### Memory map (example programs)

| Address | Use |
|---|---|
| `0x0000_0000` | program image |
| `0x0000_2000` | constants and data buffers |
| `0x0000_3000` | result word (failure count) |
| `0xFFFF_FFFF_FFFF_FFF0` | console: write 8 bytes, printed as hex on the host |

The address space size is compile-time configurable (`MEM_BYTES`, default
16384, must be a power of two). The synthesis flow builds a 4 KiB instance so
the RAM stays reasonable.

## Repository layout

```
rtl/        defs.vh alu.v regfile.v immgen.v decoder.v core.v mem.v soc.v
sim/        tb.v                self-checking testbench
sw/         isa.py              ISA table + encoder/decoder (single source of truth)
            asm.py              two-pass assembler (pseudo-ops, labels, 1f/1b)
            disasm.py           disassembler
            emu.py              reference emulator / golden model
            check.py            RTL vs emulator comparison
            check_isa.py        encoding + opcode conformance checks
            encodings.txt       ground-truth encodings from LLVM's assembler
            programs/*.s        nine verified example programs
syn/        synth.ys synth_core.ys synth_ecp5.ys formal_alu.ys
formal/     alu_formal.v        bit-level reference model for the ALU proof
```

## Toolchain

The whole software stack is self-contained Python; no RISC-V GCC is needed.

```sh
python3 sw/asm.py prog.s -o prog.hex -l prog.lst -s prog.sym
python3 sw/emu.py prog.hex -o prog.log -d prog.mem
python3 sw/disasm.py prog.hex
python3 sw/check.py prog prog.rtl.log prog.emu.log prog.rtl.mem prog.emu.mem
```

Supported assembler conveniences: `li`, `la`, `call`, `j`, `jr`, `ret`, `mv`,
`nop`, `neg`, `not`, `seqz`, `snez`, `sltz`, `sgtz`, `beqz`, `bnez`, `blez`,
`bgez`, `bltz`, `bgtz`, plus `.org`, `.align`, `.byte/.half/.word/.dword`,
`.zero`, `.asciz/.string/.ascii`, `.equ`, and numeric local labels (`1f`/`1b`).

`li`/`la` materialise any sign-extended 32-bit value as `lui` + `addiw`, which
is correct for the awkward top-of-range cases that a naive `lui` + `addi`
gets wrong. Wide 64-bit constants live in `.dword` data and are loaded with
`ld`.

## How it is tested

Five independent layers, all wired into `make test` / `make all`:

1. **ISA conformance** (`sw/check_isa.py`)
   * 60 instructions assembled and compared against words emitted by LLVM's
     RISC-V assembler (`sw/encodings.txt`), including negative branch offsets
     and the extreme ±1 MiB jump offsets;
   * every legal branch offset (−4096…4094) and a wide sample of jump offsets
     are encoded and decoded and compared against a reference bit-layout
     written directly from the ISA spec;
   * every opcode constant in `rtl/defs.vh` is compared with `sw/isa.py`.
2. **Program self-checks.** Each program compares its own results with
   independently computed expectations and increments a failure counter.
   Results are also stored at `0x3000`, so a program that reports a failure can
   never pass the flow.
3. **Golden-model cross-check** (`sw/check.py`). The RTL simulation and the
   Python emulator must produce byte-identical console logs *and* byte-identical
   final 16 KiB memory images.
4. **Formal proof** (`make formal`). The ALU is proven equivalent to a
   bit-level reference model (ripple-carry adders, barrel shifters, an
   MSB-first comparator) for every opcode and every input, with a single SAT
   query.
5. **Randomized differential testing** (`make fuzz`). Random straight-line
   programs — random ALU chains, all load/store widths at random scratch
   addresses, and forward branches/jumps over random shadow lengths — are
   simulated on the RTL and in the emulator, and the complete final memory
   images must match.

```
PASS smoke     (1 console line, 16384 bytes of memory match)
PASS alu       ...
PASS mem       ...
PASS branch    ...
PASS jump      ...
PASS hazard    ...
PASS fib       ...
PASS sort      ...
PASS wide      ...
PASS ISA checks (32801 encodings, round-trips and opcode constants)
PASS fuzz (25/25 random programs)
```

### The example programs

| Program | What it exercises |
|---|---|
| `smoke` | fetch, decode, execute, store, console, ECALL |
| `alu` | all arithmetic/logic ops, 64-bit shifts, `slt` vs `sltu`, `*W` forms, `lui`/`auipc` |
| `mem` | every load/store width, sign/zero extension, byte enables, unaligned access |
| `branch` | all six branches, taken/not-taken, loops, shadow-instruction flushing |
| `jump` | `jal`/`jalr`, link values, nested calls, computed and bit-0-cleared targets |
| `hazard` | forwarding distances 1–3, load-use stalls, load→store data, load→branch |
| `fib` | Fibonacci 30 (32-bit) and 90 (64-bit) in registers and through memory |
| `sort` | signed bubble sort of twelve 64-bit numbers, order + checksum verification |
| `wide` | shift-add 64×64 multiply, bit reversal, popcount, rotate, `lw`/`lwu` rules |

## Synthesis results

Generic Yosys (`synth`) mapping to internal gates; the core figure excludes
memory.

| Design | Cells | Flip-flops |
|---|---|---|
| `core` (flattened, generic gates) | 15,310 | 2,782 (2,048 in the register file) |
| `soc` with 4 KiB RAM (generic gates) | 887,031 | 35,550 |
| `soc` with 512 B RAM (ECP5) | 90,047 LUT4 + 284 CCU2C | 6,876 |

The generic SoC number is dominated by `memory_map` turning the byte-wide,
asynchronous-read RAM into flip-flops and read muxes. On ECP5 the same thing
happens in logic: the array cannot use block RAM because its read port is
asynchronous, so most of the 90 k LUT4s are the eight byte-lane read muxes.
A production FPGA build would use a synchronous-read memory (one cycle of
fetch latency) and map it to EBRs.

To reduce the generic SoC netlist size, lower `MEM_BYTES` in `syn/synth.ys`
(or add `-DMEM_BYTES=<n>` on the `read_verilog` line).

## GDSII (Sky130 ASIC)

`make gds` runs the CPU core through OpenLane 2 and produces a Sky130 GDSII.
It is optional and slow (roughly an hour), so it is not part of `make all`.

```sh
make gds                              # core, 20 ns, sky130A
make gds GDS_CLOCK=25 GDS_TAG=core25  # longer period, separate run
```

The first run pulls the OpenLane 2 Docker image and fetches the Sky130 PDK
into `~/.volare` (about 2.3 GB). Besides `GDS_CLOCK` and `GDS_TAG`, the
variables `GDS_PDK`, `OPENLANE_IMAGE` and `PDK_ROOT` are passed through to
`syn/openlane/run.sh`.

Outputs land in `build/gds/<GDS_TAG>/`:

| Path | Contents |
|---|---|
| `gds/core.gds` | KLayout streamout — use this GDSII |
| `mag_gds/core.magic.gds` | Magic streamout |
| `lef/`, `def/`, `lib/`, `sdf/`, `spef/` | views for downstream tools |
| `metrics.csv` | area, timing, power and DRC metrics |

The complete OpenLane run directory is `syn/openlane/runs/<GDS_TAG>/`. An
interrupted run resumes there, so use a fresh `GDS_TAG` after changing the
RTL or the flow config (`syn/openlane/core.json`).

Only the core is taken to GDSII: the SoC's unified RAM has an asynchronous
read port and does not map cleanly to standard cells. At the default 20 ns
the flow closes hold timing but misses setup by about 3.7 ns at the slow
corner; use `GDS_CLOCK=25` or pipeline the core for a timing-clean result.

## Limitations and next steps

The design deliberately stops at RV64I so that it stays readable:

* no CSRs, traps, or interrupts (`ECALL` simply halts the simulation);
* no M/A/F/D extensions, no compressed instructions;
* no caches, MMU, or branch prediction (2-cycle branch penalty);
* unified instruction/data memory with a combinational instruction port.

Natural next steps: add the M extension to the ALU, a CSR file plus trap
handling (`mtvec`/`mepc`/`mcause`), a branch target buffer, or split I/D
memories with a real bus interface.

## License

Provided as-is for study and experimentation.
