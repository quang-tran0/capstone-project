# Bare-metal TPU runner for the KV260 (A53 core 0), loaded over JTAG.
#
#   make            build build/tpu_runner.elf
#   make run        load the bitstream and the runner on the board (sw/scripts/run_jtag.tcl)
#   make clean
#
# Toolchain: aarch64-none-elf-gcc of Vitis. XILINX_ROOT defaults to ~/Source/2025.1.

XILINX_ROOT ?= $(HOME)/Source/2025.1
CROSS       ?= $(XILINX_ROOT)/Vitis/gnu/aarch64/lin/aarch64-none/bin/aarch64-none-elf-
XSDB        ?= $(XILINX_ROOT)/Vivado/bin/xsdb
CC          := $(CROSS)gcc
OBJDUMP     := $(CROSS)objdump
SIZE        := $(CROSS)size

BUILD := build
TARGET := $(BUILD)/tpu_runner.elf

SRCS := src/startup.S src/main.c src/gemm_job.c src/op_job.c src/libc.c src/mmu.c src/ops.c src/minilm.c src/tokenizer.c src/gemm_cpu.c \
        src/console.c \
        drivers/tpu.c drivers/axi_dma.c drivers/uart.c
OBJS := $(patsubst %,$(BUILD)/%.o,$(basename $(SRCS)))

# -mgeneral-regs-only: integer code only. -mstrict-align: the boot code runs
# before the MMU is on, when every access is Device memory and must be aligned.
CFLAGS := -O2 -g -std=c11 -Wall -Wextra -Werror -ffreestanding -fno-builtin \
          -mcpu=cortex-a53 -mgeneral-regs-only -mstrict-align -Iinclude
LDFLAGS := -nostdlib -nostartfiles -T src/link.ld -Wl,--gc-sections -Wl,-Map=$(BUILD)/tpu_runner.map

.PHONY: all run clean
all: $(TARGET)

$(TARGET): $(OBJS) src/link.ld
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(OBJS) -lgcc
	$(SIZE) $@

# The tokenizer uses doubles (Unigram scores), like the HuggingFace implementation.
$(BUILD)/src/tokenizer.o: CFLAGS := $(filter-out -mgeneral-regs-only,$(CFLAGS))
# The CPU GEMM baseline: NEON multiply-accumulate.
$(BUILD)/src/gemm_cpu.o: CFLAGS := $(filter-out -mgeneral-regs-only -O2,$(CFLAGS)) -O3

$(BUILD)/%.o: %.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c -o $@ $<

$(BUILD)/%.o: %.S
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c -o $@ $<

run: $(TARGET)
	$(XSDB) scripts/run_jtag.tcl

clean:
	rm -rf $(BUILD)
