# Every rtl/bedrock_*.sv is linted, every tb/test_*.py is simulated and every
# formal/*.sby is proven, so a new block joins `make` and CI by adding its files.
# Run one piece with e.g. `make lint-bedrock_counter` or `make formal-counter`.

SHELL := /bin/bash

RTL   := $(sort $(wildcard rtl/bedrock_*.sv))
TOPS  := $(sort $(wildcard fpga/*_top.sv))
SBY   := $(sort $(wildcard formal/*.sby))

LINT_RTL    := $(RTL:rtl/%.sv=lint-%)
LINT_TOPS   := $(TOPS:fpga/%.sv=lint-%)
FORMAL_JOBS := $(SBY:formal/%.sby=formal-%)

# sky130 cell library, fetched on demand from a pinned OpenROAD-flow-scripts
# commit. It lives outside build/ so that `make clean` doesn't delete it.
LIB        := pdk/sky130_fd_sc_hd__tt_025C_1v80.lib
LIB_COMMIT := b5dceb3c08fd30c9a1c5c0587bc6a57e0392080a
LIB_SHA256 := ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9
LIB_URL    := https://raw.githubusercontent.com/The-OpenROAD-Project/OpenROAD-flow-scripts/$(LIB_COMMIT)/flow/platforms/sky130hd/lib/$(notdir $(LIB))

.PHONY: all lint sim formal fpga sky130 load clean $(LINT_RTL) $(LINT_TOPS) $(FORMAL_JOBS)
all: lint sim formal

lint: $(LINT_RTL) $(LINT_TOPS)

$(LINT_RTL): lint-%:
	verilator --lint-only -Wall -sv -y rtl rtl/$*.sv

$(LINT_TOPS): lint-%:
	verilator --lint-only -Wall -sv -y rtl fpga/$*.sv

sim:
	pytest -q tb

formal: $(FORMAL_JOBS)

$(FORMAL_JOBS): formal-%:
	cd formal && sby -f $*.sby

fpga:
	mkdir -p build
	yosys -q -p "read_verilog -sv rtl/bedrock_counter.sv fpga/blinky_top.sv; synth_gowin -top blinky_top -family gw2a -json build/blinky.json"
	nextpnr-himbaechel --json build/blinky.json --write build/blinky_pnr.json --device GW2AR-LV18QN88C8/I7 --vopt family=GW2A-18C --vopt cst=fpga/tangnano20k.cst --freq 27
	gowin_pack -c -d GW2A-18C -o build/blinky.fs build/blinky_pnr.json

sky130: $(LIB)
	yosys -p "read_verilog -sv rtl/bedrock_counter.sv; synth -flatten -top bedrock_counter; dfflibmap -liberty $(LIB); abc -liberty $(LIB); stat -liberty $(LIB)"

$(LIB):
	mkdir -p $(@D)
	curl -fsSL -o $@.tmp "$(LIB_URL)"
	echo "$(LIB_SHA256)  $@.tmp" | sha256sum -c -
	mv $@.tmp $@

load:
	openFPGALoader -b tangnano20k build/blinky.fs

# Under formal/, deletes only what sby made: work directories (recognised by
# their logfile.txt), status databases, and directories left empty.
clean:
	rm -rf build
	find formal -mindepth 2 -maxdepth 2 -name logfile.txt -printf '%h\0' | xargs -0r rm -rf
	find formal -mindepth 2 -maxdepth 2 -name status.sqlite -delete
	find formal -mindepth 1 -maxdepth 1 -type d -empty -delete
