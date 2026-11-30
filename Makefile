SHELL := /bin/bash

PYTHON   ?= python3
IVERILOG ?= iverilog
VVP      ?= vvp
YOSYS    ?= yosys

BUILD := build
RTL   := rtl/alu.v rtl/regfile.v rtl/immgen.v rtl/decoder.v rtl/core.v rtl/mem.v rtl/soc.v
HDR   := rtl/defs.vh
SW    := $(wildcard sw/*.py)

GDS_CLOCK ?= 20
GDS_PDK   ?= sky130A
GDS_TAG   ?= core-$(GDS_CLOCK)ns
GDS_DESIGN ?= core
GDS_GDS   := $(BUILD)/gds/$(GDS_TAG)/gds/$(GDS_DESIGN).gds

ASM_SRC := $(wildcard sw/programs/*.s)
PROGS   := $(patsubst sw/programs/%.s,%,$(ASM_SRC))
CHECKS  := $(addprefix $(BUILD)/,$(addsuffix .check,$(PROGS)))

.PHONY: all test sim synth synth-core synth-ecp5 gds formal fuzz lint run wave dis clean help

.SECONDARY:

all: test synth formal

## ---------------------------------------------------------------------------
## Software build
## ---------------------------------------------------------------------------

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/%.hex: sw/programs/%.s $(SW) | $(BUILD)
	$(PYTHON) sw/asm.py $< -o $@ -l $(BUILD)/$*.lst -s $(BUILD)/$*.sym

## ---------------------------------------------------------------------------
## RTL simulation + golden-model comparison
## ---------------------------------------------------------------------------

$(BUILD)/tb.vvp: sim/tb.v $(RTL) $(HDR) | $(BUILD)
	$(IVERILOG) -g2012 -Wall -DSIMULATION -I rtl -o $@ sim/tb.v $(RTL)

$(BUILD)/%.rtl.log: $(BUILD)/%.hex $(BUILD)/tb.vvp
	$(VVP) $(BUILD)/tb.vvp +prog=$< +log=$@ \
		+dump=$(BUILD)/$*.rtl.mem +maxcycles=200000

$(BUILD)/%.emu.log: $(BUILD)/%.hex sw/emu.py $(SW) | $(BUILD)
	$(PYTHON) sw/emu.py $< -o $@ -d $(BUILD)/$*.emu.mem

$(BUILD)/%.check: $(BUILD)/%.rtl.log $(BUILD)/%.emu.log sw/check.py
	$(PYTHON) sw/check.py $* $(BUILD)/$*.rtl.log $(BUILD)/$*.emu.log \
		$(BUILD)/$*.rtl.mem $(BUILD)/$*.emu.mem
	@touch $@

$(BUILD)/isa.check: sw/check_isa.py sw/encodings.txt $(SW) $(HDR) | $(BUILD)
	$(PYTHON) sw/check_isa.py
	@touch $@

sim: $(addprefix $(BUILD)/,$(addsuffix .rtl.log,$(PROGS)))

test: $(BUILD)/isa.check $(CHECKS)
	@echo "All $(words $(PROGS)) programs match the emulator and their self-checks."

## ---------------------------------------------------------------------------
## Yosys flows
## ---------------------------------------------------------------------------

synth: $(RTL) $(HDR) syn/synth.ys | $(BUILD)
	set -o pipefail; $(YOSYS) -s syn/synth.ys | tee $(BUILD)/synth.log

synth-core: $(RTL) $(HDR) syn/synth_core.ys | $(BUILD)
	set -o pipefail; $(YOSYS) -s syn/synth_core.ys | tee $(BUILD)/synth_core.log

synth-ecp5: $(RTL) $(HDR) syn/synth_ecp5.ys | $(BUILD)
	set -o pipefail; $(YOSYS) -s syn/synth_ecp5.ys | tee $(BUILD)/synth_ecp5.log

## ---------------------------------------------------------------------------
## ASIC flow: Sky130 GDSII via OpenLane 2 (Docker, ~1 hour)
## ---------------------------------------------------------------------------

# make gds
# make gds GDS_CLOCK=25 GDS_TAG=core-25ns
gds:
	@command -v docker >/dev/null 2>&1 || \
		{ echo "make gds needs Docker (https://docs.docker.com/get-docker/)" >&2; exit 1; }
	CLOCK_PERIOD=$(GDS_CLOCK) RUN_TAG=$(GDS_TAG) PDK=$(GDS_PDK) \
		OPENLANE_IMAGE=$(OPENLANE_IMAGE) syn/openlane/run.sh
	@echo "GDSII: $(GDS_GDS)"

formal: rtl/alu.v $(HDR) formal/alu_formal.v syn/formal_alu.ys | $(BUILD)
	set -o pipefail; $(YOSYS) -s syn/formal_alu.ys | tee $(BUILD)/formal_alu.log

fuzz: $(BUILD)/tb.vvp
	$(PYTHON) sw/fuzz.py --iters 25 --length 200

lint: | $(BUILD)
	$(IVERILOG) -g2012 -Wall -DSIMULATION -I rtl -o /dev/null sim/tb.v $(RTL)

## ---------------------------------------------------------------------------
## Convenience
## ---------------------------------------------------------------------------

# make run PROG=smoke
run: $(BUILD)/$(PROG).rtl.log
	@echo "--- $(PROG) console ---"
	@cat $<
	@echo "--- result word ---"
	@$(PYTHON) -c "import sys; m=open('$(BUILD)/$(PROG).rtl.mem').read().split(); \
		v=sum(int(m[0x3000+i],16)<<(8*i) for i in range(8)); print('failures =', v)"

# make wave PROG=smoke
wave: $(BUILD)/$(PROG).hex $(BUILD)/tb.vvp
	$(VVP) $(BUILD)/tb.vvp +prog=$(BUILD)/$(PROG).hex +vcd \
		+log=/dev/null +dump=/dev/null
	@echo "wrote build/tb.vcd"

# make dis PROG=smoke
dis: $(BUILD)/$(PROG).hex
	$(PYTHON) sw/disasm.py $< | sed -n '1,80p'

stats:
	@echo "programs: $(words $(PROGS))"

clean:
	rm -rf $(BUILD)

help:
	@echo "make           build, simulate, cross-check and synthesise everything"
	@echo "make test      assemble + RTL simulation + emulator comparison"
	@echo "make sim       run the RTL simulations only"
	@echo "make synth     generic Yosys synthesis of the SoC (gate netlist + stats)"
	@echo "make synth-core  generic Yosys synthesis of the CPU core alone"
	@echo "make synth-ecp5  map the SoC to an ECP5 FPGA (slow; 512-byte LUT RAM)"
	@echo "make gds       Sky130 GDSII of the core via OpenLane 2 (slow; needs Docker)"
	@echo "make formal    Yosys SAT equivalence proof for the ALU"
	@echo "make fuzz      randomized RTL-vs-emulator differential test"
	@echo "make run PROG=smoke   show one program's console output and result"
	@echo "make dis PROG=smoke   disassemble one program"
	@echo "make wave PROG=smoke  write build/tb.vcd for a program"
	@echo "make clean     remove build/"
