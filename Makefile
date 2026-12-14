# Top-level entry point: RTL simulation, synthesis, lint, documents and cleanup.
# Simulation recipes live in hw/sim/Makefile; this file forwards to them, and
# variables given on the command line (TESTNAME=, SEED=, WAVE=, ...) reach it
# automatically. `make` alone lists the targets.

# ---------------------------------------------------------------------------
# Shell: every recipe here and in hw/sim/Makefile is POSIX shell.
#  - Linux/macOS, Git Bash, MSYS2 (MSYSTEM set): make finds sh, nothing to do.
#  - Windows from PowerShell/cmd: native GNU make (scoop, choco, winget) falls
#    back to cmd.exe when no sh.exe is on PATH, so SHELL is pointed at Git for
#    Windows' bash. Git installed elsewhere?  make <target> GIT_BASH=<bash.exe>
# ---------------------------------------------------------------------------
ifeq ($(OS),Windows_NT)
  ifndef MSYSTEM
    empty :=
    space := $(empty) $(empty)
    # $(wildcard) needs spaces escaped; '?' keeps a found path as one word
    winpath_esc = $(subst $(space),\$(space),$(subst \,/,$(1)))
    find_file = $(subst $(space),?,$(wildcard $(call winpath_esc,$(1))))
    # Git for Windows install locations, checked in this order: installer,
    # winget or choco (system, then per-user), scoop (custom, default, global)
    GIT_BASH ?= $(subst ?,$(space),$(firstword \
        $(call find_file,C:/Program Files/Git/bin/bash.exe) \
        $(call find_file,$(LOCALAPPDATA)/Programs/Git/bin/bash.exe) \
        $(if $(SCOOP),$(call find_file,$(SCOOP)/apps/git/current/bin/bash.exe)) \
        $(call find_file,$(USERPROFILE)/scoop/apps/git/current/bin/bash.exe) \
        $(if $(SCOOP_GLOBAL),$(call find_file,$(SCOOP_GLOBAL)/apps/git/current/bin/bash.exe)) \
        $(call find_file,C:/ProgramData/scoop/apps/git/current/bin/bash.exe)))
    ifeq ($(call find_file,$(GIT_BASH)),)
      $(error Git Bash not found. Install Git for Windows, run make from Git Bash, or pass GIT_BASH=<path to bash.exe>)
    endif
    SHELL := $(GIT_BASH)
    # Simple recipe lines are run by make without a shell, so the GNU tools
    # (rm, find, ...) must come before Windows' own find.exe on PATH.
    export PATH := $(subst /bin/bash.exe,/usr/bin,$(GIT_BASH));$(PATH)
  endif
endif

# Git hooks of the repo (.githooks/, decision 0009): the pre-commit hook hides this machine's
# paths in every committed file. Enabled the first time make runs in a clone; a hooksPath the
# user set already is left alone.
ifeq ($(shell git config --get core.hooksPath 2>/dev/null),)
  $(shell git config core.hooksPath .githooks 2>/dev/null)
endif

SIM_DIR    := hw/sim
SYNTH_DIR  := hw/synth
RTL_DIR    := hw/rtl
DOC_DIRS   := docs/report

# make synth BLOCK=<name> [MHZ=200]; blocks are listed in hw/synth/run_ooc.tcl
BLOCK ?=
MHZ   ?= 200

VIVADO    ?= vivado
VERIBLE   ?= verible-verilog-lint
VERILATOR ?= verilator
RUFF      ?= ruff

# clang-format / clang-tidy: from PATH, else the LLVM that Visual Studio installs on Windows
# ("C++ Clang tools" component). Recursive (=), so the lookup runs only for lint-c/format-c.
VS_LLVM_BIN = $(shell command -v clang-format >/dev/null 2>&1 || \
    for d in "/c/Program Files/Microsoft Visual Studio"/*/*/VC/Tools/Llvm/x64/bin; do \
        [ -x "$$d/clang-format.exe" ] && { echo "$$d"; break; }; done)
CLANG_FORMAT ?= $(if $(VS_LLVM_BIN),"$(VS_LLVM_BIN)/clang-format.exe",clang-format)
CLANG_TIDY   ?= $(if $(VS_LLVM_BIN),"$(VS_LLVM_BIN)/clang-tidy.exe",clang-tidy)

# Include paths for clang-tidy: those of the cross compiler of the runner (as in sw/Makefile) and
# of the host compiler of sw/host/*.c, read from `gcc -E -v`.
ifeq ($(OS),Windows_NT)
  XILINX_ROOT ?= C:/Xilinx/2025.1
  CROSS       ?= $(XILINX_ROOT)/Vitis/gnu/aarch64/nt/aarch64-none/bin/aarch64-none-elf-
else
  XILINX_ROOT ?= $(HOME)/Source/2025.1
  CROSS       ?= $(XILINX_ROOT)/Vitis/gnu/aarch64/lin/aarch64-none/bin/aarch64-none-elf-
endif
HOST_CC     ?= cc
inc_dirs     = $(shell echo | $(1) -xc -E -v - 2>&1 | \
                 sed -n '/<\.\.\.> search starts/,/End of search/s/^ //p')
AARCH64_INC  = $(call inc_dirs,$(CROSS)gcc)
HOST_INC     = $(call inc_dirs,$(HOST_CC))
HOST_TARGET  = $(shell $(HOST_CC) -dumpmachine)
C_FILES      = $(shell git ls-files 'sw/*.c' 'sw/*.h')
C_RUNNER     = $(shell git ls-files 'sw/src/*.c' 'sw/drivers/*.c')
C_HOST       = $(shell git ls-files 'sw/host/*.c')

# Official RTL, in the order of hw/rtl/rtl.f (comments and blank lines removed)
RTL_FILES = $(addprefix $(RTL_DIR)/,$(shell sed -e 's://.*::' -e '/^[[:space:]]*$$/d' \
              $(RTL_DIR)/rtl.f))
# Protocol checkers (simulation only), in the order of hw/sva/sva.f
SVA_FILES = $(addprefix hw/sva/,$(shell sed -e 's://.*::' -e '/^[[:space:]]*$$/d' hw/sva/sva.f))

# LaTeX auxiliary files, removed by name too: a build started outside the
# document folder (latexmk -cd, an editor) leaves them next to the sources,
# where latexmk -C does not look.
TEX_AUX := aux bbl bcf blg fdb_latexmk fls lof log lot out run.xml toc xdv synctex(busy)

SIM_GOALS := build run all regress list wave cov_merge lint-rtl \
             uvm-build uvm-run uvm-regress uvm-list

.DEFAULT_GOAL := help
.PHONY: help $(SIM_GOALS) check synth lint lint-verilator lint-py format-py lint-c format-c \
        report report-print docs \
        clean clean-sim clean-synth clean-py clean-docs clean-docs-all distclean

##@ Simulation (QuestaSim, hw/sim/Makefile)
build:        ## Compile the official RTL and the common testbench
run:          ## Run one test: TESTNAME=<test> [SEED=n|random] [WAVE=1] [RUNARG=...]
all:          ## build + run
regress:      ## Run every entry of hw/sim/regress.list, report in hw/sim/regress.rpt
list:         ## List the available tests
wave:         ## Open the waveform of the last run (needs WAVE=1 on that run)
cov_merge:    ## Merge the coverage databases of the runs made with COV=1
lint-rtl:     ## Elaborate every file of hw/rtl/rtl.f together with Icarus

$(SIM_GOALS):
	$(MAKE) -C $(SIM_DIR) $@

check: lint-rtl regress ## lint-rtl, then the full regression

##@ UVM (Vivado xsim, built-in UVM 1.2; hw/uvm/, tests in hw/sim/uvm_regress.list)
uvm-build:    ## Compile hw/uvm/uvm.f (agents, protocol checkers, self-test bench)
uvm-run:      ## Run one test: UVM_TEST=<test> [SEED=n|random] [UVM_VERBOSITY=UVM_HIGH]
uvm-regress:  ## Run every entry of hw/sim/uvm_regress.list, report in hw/sim/uvm_regress.rpt
uvm-list:     ## List the available UVM tests

##@ Implementation (Vivado, KV260)
synth: ## Post-route timing and utilization: BLOCK=<name> [MHZ=200]
	@test -n "$(BLOCK)" || { echo "Usage: make synth BLOCK=<name> [MHZ=$(MHZ)]" \
		"(blocks: see hw/synth/run_ooc.tcl)"; exit 1; }
	@mkdir -p $(SYNTH_DIR)/build
	$(VIVADO) -mode batch -log $(SYNTH_DIR)/build/vivado_$(BLOCK).log \
		-journal $(SYNTH_DIR)/build/vivado_$(BLOCK).jou \
		-source $(SYNTH_DIR)/run_ooc.tcl -tclargs $(BLOCK) $(MHZ)

lint: ## Verible lint of the official RTL and hw/sva (config/.rules.verible_lint)
	@command -v $(VERIBLE) >/dev/null || { echo "$(VERIBLE) not found on PATH"; exit 1; }
	$(VERIBLE) --rules_config=config/.rules.verible_lint $(RTL_FILES) $(SVA_FILES)

lint-verilator: ## Verilator -Wall lint of the official RTL, top tpu_top (config/verilator.vlt)
	@command -v $(VERILATOR) >/dev/null || { echo "$(VERILATOR) not found on PATH"; exit 1; }
	$(VERILATOR) --lint-only -Wall --top-module tpu_top config/verilator.vlt $(RTL_FILES)

##@ Software lint and format (decision: docs/decisions/0006-lint-and-format-tools.md)
lint-py: ## Ruff lint + format check of the Python (ruff.toml)
	@command -v $(RUFF) >/dev/null || { echo "$(RUFF) not found on PATH"; exit 1; }
	$(RUFF) check .
	$(RUFF) format --check .

format-py: ## Ruff: format the Python and apply the safe lint fixes (rewrites files)
	@command -v $(RUFF) >/dev/null || { echo "$(RUFF) not found on PATH"; exit 1; }
	$(RUFF) format .
	$(RUFF) check --fix .

lint-c: ## clang-format check + clang-tidy of sw/ (sw/.clang-format, sw/.clang-tidy)
	$(CLANG_FORMAT) --style=file --dry-run --Werror $(C_FILES)
	$(CLANG_TIDY) --quiet $(C_RUNNER) -- --target=aarch64-none-elf -std=c11 -ffreestanding \
		-Isw/include $(addprefix -isystem ,$(AARCH64_INC))
	$(CLANG_TIDY) --quiet $(C_HOST) -- --target=$(HOST_TARGET) -std=c11 -Isw/include \
		$(addprefix -isystem ,$(HOST_INC))

format-c: ## clang-format every C file of sw/ in place (rewrites files)
	$(CLANG_FORMAT) --style=file -i $(C_FILES)

##@ Documents (latexmk, settings in docs/report/latexmkrc)
report: ## Build docs/report/HK261-DAGD1-579.pdf (one-sided, no blank pages: the PDF to submit)
	cd docs/report && latexmk

report-print: ## Build docs/report/HK261-DAGD1-579-print.pdf (two-sided, for printing on paper)
	cd docs/report && REPORT_PRINT=1 latexmk

docs: report ## Build the documents (only the report)

##@ Cleanup (nothing tracked by git is removed)
clean: clean-sim clean-synth clean-py ## Simulation, synthesis and Python output (keeps the PDFs)

clean-sim: ## QuestaSim and xsim output in hw/sim
	$(MAKE) -C $(SIM_DIR) clean
	rm -rf $(SIM_DIR)/xsim $(SIM_DIR)/xsim.dir

# hw/synth/reports/ is tracked (CLAUDE.md requires the reports), so it stays.
clean-synth: ## Vivado checkpoints and logs (keeps hw/synth/reports/)
	rm -rf $(SYNTH_DIR)/build $(SYNTH_DIR)/out $(SYNTH_DIR)/clockInfo.txt
	rm -rf .Xil vivado*.jou vivado*.log vivado_pid* dfx_runtime.txt

# Virtual environments and weights are pruned: their caches are not ours.
clean-py: ## Python caches (__pycache__, .pytest_cache, .ruff_cache)
	find . \( -name .git -o -name .venv -o -name models -o -name weights \) -prune \
		-o -type d \( -name __pycache__ -o -name .pytest_cache -o -name .ruff_cache \) \
		-exec rm -rf {} +

clean-docs: ## LaTeX auxiliary files of the report (keeps the PDF)
	rm -rf $(addsuffix /build,$(DOC_DIRS))
	find $(DOC_DIRS) -type f \( $(foreach e,$(TEX_AUX),-name '*.$(e)' -o) -false \) -delete

clean-docs-all: clean-docs ## Same, and also the PDFs and SyncTeX files
	rm -f docs/report/HK261-DAGD1-579.pdf docs/report/HK261-DAGD1-579.synctex.gz
	rm -f docs/report/HK261-DAGD1-579-print.pdf docs/report/HK261-DAGD1-579-print.synctex.gz

# Not removed: temp/ (scratch notes and code), .venv/, pretrained/.
distclean: clean clean-docs-all ## Everything that is built

help: ## Show this message
	@echo "Usage: make <target> [VAR=value ...]"
	@awk 'BEGIN { FS = ":.*## " } \
		/^##@/ { printf "\n%s\n", substr($$0, 5) } \
		/^[a-zA-Z_-]+:.*## / { printf "  %-15s %s\n", $$1, $$2 }' $(firstword $(MAKEFILE_LIST))
