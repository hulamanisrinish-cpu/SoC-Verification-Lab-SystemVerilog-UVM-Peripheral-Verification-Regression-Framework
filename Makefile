# ------------------------------------------------------------------------------
# SoC Verification Lab
#   make lint                 lint the RTL
#   make run TEST=timer_irq   build + run one lite (Verilator) test, SEED=n
#   make waves TEST=...       same, dumps build/waves.vcd  (open with GTKWave)
#   make regress              full regression + summary (scripts/regress.py)
#   make mutants              inject known bugs; testbench MUST fail on each
#   make uvm SIM=questa       run the UVM testbench (needs a UVM-capable simulator)
# ------------------------------------------------------------------------------
TEST ?= all
SEED ?= 1
SIM  ?= questa
BUILD := build

RTL  := rtl/apb_if.sv rtl/timer_periph.sv rtl/apb_assertions.sv
LITE := tb/lite/lite_pkg.sv tb/lite/tb_top.sv
VFLAGS := --binary --timing --assert -Wno-fatal -Wno-WIDTH -Wno-UNUSEDSIGNAL \
          -Wno-DECLFILENAME -Wno-INITIALDLY --top-module tb_top $(VDEFS)

.PHONY: all lint build run waves regress mutants uvm clean
all: regress

lint:
	verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL \
	  --top-module timer_periph rtl/timer_periph.sv

build:
	@mkdir -p $(BUILD)
	verilator $(VFLAGS) -Mdir $(BUILD)/obj $(RTL) $(LITE)

run: build
	./$(BUILD)/obj/Vtb_top +TEST=$(TEST) +verilator+seed+$(SEED) +verilator+rand+reset+2

waves:
	@mkdir -p $(BUILD)
	verilator $(VFLAGS) --trace -Mdir $(BUILD)/obj_waves $(RTL) $(LITE)
	cd $(BUILD) && ./obj_waves/Vtb_top +TEST=$(TEST) +verilator+seed+$(SEED) +WAVES
	@echo "wrote $(BUILD)/waves.vcd  (gtkwave $(BUILD)/waves.vcd)"

regress:
	python3 scripts/regress.py --seeds 5

mutants:
	python3 scripts/regress.py --mutants

# ---- UVM (Questa / VCS / Xcelium); Verilator cannot run UVM -------------------
uvm:
	python3 scripts/run_uvm.py --sim $(SIM) --test $(or $(UVM_TEST),rand_test) --seed $(SEED)

clean:
	rm -rf $(BUILD) regress_results *.vcd transcript work
