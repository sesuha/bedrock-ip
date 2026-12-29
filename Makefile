# Every rtl/bedrock_*.sv is linted, every tb/test_*.py is simulated, every
# formal/*.sby is proven and every fpga/*_top.sv is built, so a new block joins
# `make` and CI by adding its files. Run one piece with, for example,
# `make lint-bedrock_sync_fifo`, `make sim-sync_fifo` or `make formal-sync_fifo`.

SHELL := /bin/bash

# Independent jobs run side by side. Use `make JOBS=1` to run them in order.
JOBS ?= $(shell n=$$(nproc); echo $$((n < 8 ? n : 8)))
MAKEFLAGS += -j$(JOBS) --output-sync=target --no-print-directory

RTL   := $(sort $(wildcard rtl/bedrock_*.sv))
TOPS  := $(sort $(wildcard fpga/*_top.sv))
TESTS := $(sort $(wildcard tb/test_*.py))
SBY   := $(sort $(wildcard formal/*.sby))

LINT_JOBS   := $(RTL:rtl/%.sv=lint-%) $(TOPS:fpga/%.sv=lint-%)
SIM_JOBS    := $(TESTS:tb/test_%.py=sim-%)
FORMAL_JOBS := $(SBY:formal/%.sby=formal-%)
FPGA_JOBS   := $(TOPS:fpga/%_top.sv=fpga-%)

# sky130 cell library, fetched on demand from a pinned OpenROAD-flow-scripts
# commit. It lives outside build/ so that `make clean` doesn't delete it.
LIB        := pdk/sky130_fd_sc_hd__tt_025C_1v80.lib
LIB_COMMIT := b5dceb3c08fd30c9a1c5c0587bc6a57e0392080a
LIB_SHA256 := ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9
LIB_URL    := https://raw.githubusercontent.com/The-OpenROAD-Project/OpenROAD-flow-scripts/$(LIB_COMMIT)/flow/platforms/sky130hd/lib/$(notdir $(LIB))

# AXI-Lite properties by Dan Gisselquist (ZipCPU), Apache-2.0, fetched the same way.
FAXIL        := third_party/faxil_slave.v
FAXIL_SHA256 := b2b4b2a16e044e6224a17bd083b7b4ad6b6b2a67d887507b39845188fdbdc9a0
FAXIL_URL    := https://raw.githubusercontent.com/ZipCPU/wb2axip/51d9353818c20bd03daa9b4ecc281aea1a36ec3a/bench/formal/faxil_slave.v

.PHONY: all lint lint-paths lint-regen regen sim formal fpga bugs results tables docs experiment clean \
        $(LINT_JOBS) $(SIM_JOBS) $(FORMAL_JOBS) $(FPGA_JOBS)
all: lint sim formal

lint: $(LINT_JOBS) lint-paths lint-regen
$(LINT_JOBS): lint-%:
	verilator --lint-only --quiet -Wall -sv -y rtl $(wildcard rtl/$*.sv fpga/$*.sv)

lint-paths:
	python3 scripts/comb_paths.py

# Register files are generated from regen/example.yaml and checked in.
regen:
	python3 regen/regen.py
lint-regen:
	python3 regen/regen.py --check

sim: $(SIM_JOBS)
$(SIM_JOBS): sim-%:
	MAKEFLAGS= pytest -q -p no:cacheprovider tb/test_$*.py

formal: $(FORMAL_JOBS)
$(FORMAL_JOBS): formal-%:
	cd formal && sby -f $*.sby
formal-axil_faxil: $(FAXIL)

# Bitstreams for the Tang Nano 20K: build/<name>.fs
fpga: $(FPGA_JOBS)
$(FPGA_JOBS): fpga-%:
	mkdir -p build
	yosys -q -p "read_verilog -sv $(RTL) fpga/$*_top.sv; synth_gowin -nowidelut -top $*_top -family gw2a -json build/$*.json"
	nextpnr-himbaechel --json build/$*.json --write build/$*_pnr.json --device GW2AR-LV18QN88C8/I7 --vopt family=GW2A-18C --vopt cst=fpga/$*_top.cst --freq 27
	gowin_pack -c -d GW2A-18C -o build/$*.fs build/$*_pnr.json

# Load one onto the board, for example `make load-blinky`.
load-%:
	openFPGALoader -b tangnano20k build/$*.fs

# Regenerate the tables in docs/ and README.md.
# One after the other, because both write to README.md.
tables:
	$(MAKE) results
	$(MAKE) bugs
bugs: $(FAXIL)
	python3 scripts/mutate.py
# Tests use a new random seed on every run, except here, so the counts repeat.
results: export COCOTB_RANDOM_SEED := 1
results: sim formal $(LIB)
	python3 scripts/synth_table.py
experiment:
	python3 scripts/gray_experiment.py

# One page per block in docs/blocks/. The timing diagrams come from the simulation.
docs: sim
	python3 scripts/block_docs.py

$(LIB):   URL = $(LIB_URL)
$(LIB):   SHA256 = $(LIB_SHA256)
$(FAXIL): URL = $(FAXIL_URL)
$(FAXIL): SHA256 = $(FAXIL_SHA256)
$(LIB) $(FAXIL):
	mkdir -p $(@D)
	curl -fsSL -o $@.tmp "$(URL)"
	echo "$(SHA256)  $@.tmp" | sha256sum -c -
	mv $@.tmp $@

# Under formal/, deletes only what sby made: work directories (recognised by
# their logfile.txt), status databases, and directories left empty.
clean:
	rm -rf build
	find formal -mindepth 2 -maxdepth 2 -name logfile.txt -printf '%h\0' | xargs -0r rm -rf
	find formal -mindepth 2 -maxdepth 2 -name status.sqlite -delete
	find formal -mindepth 1 -maxdepth 1 -type d -empty -delete
