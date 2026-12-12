# QuestaSim flow for the common testbench (hw/tb/testbench.sv) and the tests
# in hw/testcases/. Run from anywhere with  make -C hw/sim <target>.
#
#   make build                                  compile RTL + testbench once
#   make run TESTNAME=pe_random_test SEED=7     run one test (needs build)
#   make all TESTNAME=sa_clear_test RUNARG="-gSA_ROWS=3 -gSA_COLS=5"
#   make regress                                every entry of regress.list
#   make list                                   available tests
#   make run ... WAVE=1 ; make wave             record and open a waveform
#
# UVM (hw/uvm/), with Vivado xsim and its built-in UVM 1.2:
#   make uvm-build                              compile hw/uvm/uvm.f once
#   make uvm-run UVM_TEST=agent_random_test SEED=7   run one test (needs uvm-build)
#   make uvm-regress                            every entry of uvm_regress.list
#   make uvm-list                               available UVM tests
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

# ---- UVM ----
UVM_TEST      ?= agent_smoke_test
UVM_TOP       ?= tb_agent_selftest
UVM_VERBOSITY ?= UVM_MEDIUM
UVM_LOG       ?= log/uvm_$(UVM_TEST)_$(SEED).log
UVM_DIR       := uvm_build
# Paths as seen from $(UVM_DIR); hw/uvm/uvm.f lists files relative to hw/.
UVM_FILES = $(addprefix ../../,$(shell sed -e 's://.*::' -e '/^[[:space:]]*$$/d' ../uvm/uvm.f))
UVM_INCS  := $(addprefix -i ../../uvm/,axil axis selftest)

XVLOG ?= xvlog
XELAB ?= xelab
XSIM  ?= xsim
ifeq ($(OS),Windows_NT)
  # xsim.bat splits its arguments at '=', which breaks -testplusarg NAME=value, so on
  # Windows the call goes through cmd with every plusarg in double quotes.
  xsim_cmd = cmd //c '$(XSIM) $(1)'
else
  xsim_cmd = $(XSIM) $(1)
endif

ifeq ($(COV),1)
  CMP_COV := +cover=bcestf
  SIM_COV := -coverage
  COV_CMD := coverage save -onexit log/$(TESTNAME)_$(SEED).ucdb;
endif
ifeq ($(WAVE),1)
  WAVE_CMD := log -r /*;
endif

.PHONY: help all build run regress list wave cov_merge lint-rtl clean \
        uvm-build uvm-run uvm-regress uvm-list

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

# ---- UVM ----
uvm-build:
	@mkdir -p log $(UVM_DIR)
	cd $(UVM_DIR) && $(XVLOG) -sv -L uvm $(UVM_INCS) $(UVM_FILES) -log ../log/uvm_xvlog.log
	cd $(UVM_DIR) && $(XELAB) -L uvm -timescale 1ns/1ps -debug typical $(UVM_TOP) \
		-s $(UVM_TOP) -log ../log/uvm_xelab.log

# Pass/fail as for run: one TEST PASSED line (printed by the base test when UVM reports
# no error and no fatal) and no protocol-checker failure.
uvm-run:
	@mkdir -p $(dir $(UVM_LOG))
	cd $(UVM_DIR) && $(call xsim_cmd,$(UVM_TOP) -R -sv_seed $(SEED) \
		-testplusarg "UVM_TESTNAME=$(UVM_TEST)" -testplusarg "UVM_VERBOSITY=$(UVM_VERBOSITY)" \
		-log ../$(UVM_LOG)) > /dev/null
	@grep -q 'TEST PASSED' $(UVM_LOG) || { grep -E 'UVM_(ERROR|FATAL) [^:]|TEST FAILED' \
		$(UVM_LOG) | head -5; exit 1; }
	@! grep -q '\[SVA\]' $(UVM_LOG) || { grep '\[SVA\]' $(UVM_LOG) | head -5; exit 1; }
	@echo "PASS $(UVM_TEST) seed=$(SEED) ($(UVM_LOG))"

uvm-regress:
	bash uvm_regress.sh

uvm-list:
	@sed -n 's/^ *class \([a-z0-9_]*_test\) extends.*/\1/p' ../uvm/selftest/*.sv

clean:
	rm -rf work log $(UVM_DIR)
	rm -f transcript run.log vsim.wlf modelsim.ini regress.rpt uvm_regress.rpt
