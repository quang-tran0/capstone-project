# QuestaSim flow for the common testbench (hw/tb/testbench.sv) and the tests
# in hw/testcases/. Run from anywhere with  make -C hw/sim <target>.
#
#   make build                                  compile RTL + testbench once
#   make run TESTNAME=pe_random_test SEED=7     run one test (needs build)
#   make all TESTNAME=sa_clear_test RUNARG="-gSA_ROWS=3 -gSA_COLS=5"
#   make regress                                every entry of regress.list
#   make list                                   available tests
#   make run ... WAVE=1 ; make wave             record and open a waveform
.DEFAULT_GOAL := help

TESTNAME ?= pe_mac_test
SEED     ?= 1
RUNARG   ?=
WAVE     ?= 0
COV      ?= 0

ifeq ($(SEED),random)
  override SEED := $(shell date +%s)
endif

LOG ?= log/$(TESTNAME)_$(SEED).log

VLIB ?= vlib
VLOG ?= vlog
VSIM ?= vsim
IVERILOG ?= iverilog

ifeq ($(COV),1)
  CMP_COV := +cover=bcestf
  SIM_COV := -coverage
  COV_CMD := coverage save -onexit log/$(TESTNAME)_$(SEED).ucdb;
endif
ifeq ($(WAVE),1)
  WAVE_CMD := log -r /*;
endif

.PHONY: help all build run regress list wave cov_merge lint-rtl clean

help:
	@sed -n '1,/^\.DEFAULT_GOAL/p' Makefile | grep '^#' | sed 's/^# \{0,1\}//'

all: build run

build:
	@mkdir -p log
	@test -d work || $(VLIB) work
	$(VLOG) -sv -work work $(CMP_COV) -l log/compile.log -f compile.f

# Pass/fail is the single TEST PASSED / TEST FAILED line printed by the testbench, and no
# protocol checker of hw/sva/ (elaborated as the second top, sva_bind) may have failed.
run:
	@mkdir -p $(dir $(LOG))
	$(VSIM) -c -onfinish exit -voptargs=+acc $(SIM_COV) -sv_seed $(SEED) \
		-wlf vsim.wlf -l $(LOG) $(RUNARG) work.testbench work.sva_bind +TESTNAME=$(TESTNAME) \
		-do '$(COV_CMD) $(WAVE_CMD) if {[catch {run -all}]} {quit -code 1}; quit -f'
	@ln -sf $(LOG) run.log
	@grep -q '^# TEST PASSED' $(LOG)
	@! grep -q '\[SVA\]' $(LOG) || { grep '\[SVA\]' $(LOG) | head -5; exit 1; }

regress:
	bash regress.sh

list:
	@sed -n 's/^ *"\([a-z0-9_]*\)": .*/\1/p' ../testcases/test_factory.sv

wave:
	$(VSIM) -view vsim.wlf -do 'add wave -r /testbench/*' &

cov_merge:
	vcover merge log/merged.ucdb log/*.ucdb

# Elaborate every file of rtl.f together (catches missing or misordered files).
lint-rtl:
	@mkdir -p log
	$(IVERILOG) -g2012 -Wall -o log/rtl.vvp \
		$(addprefix ../rtl/,$(shell sed -e 's://.*::' -e '/^[[:space:]]*$$/d' ../rtl/rtl.f))

clean:
	rm -rf work log
	rm -f transcript run.log vsim.wlf modelsim.ini regress.rpt
