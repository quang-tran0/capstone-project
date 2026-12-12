# 0004. Load the board over the network with U-Boot and TFTP

- Date: 2026-12-12
- Status: Accepted, not yet verified on the board
- Decided by: the team

## Context

Today the board is loaded over JTAG from the laptop at every power-on (`make -C sw run`,
`sw/host/console_setup.py`, through `sw/scripts/run_jtag.tcl` and `sw/host/tpu_jtag.py`):
system reset, bitstream, `psu_init` from our XSA, then the bare-metal runner on A53 core 0, then
the 126 MB model image written to DDR in about 3 minutes. The bitstream itself is rebuilt only
when the RTL or the block design changes.

The KV260 starter kit always boots from QSPI (the boot mode is fixed to QSPI32): the boot
firmware in QSPI ends in U-Boot, which normally continues from the SD card. The options were:

1. U-Boot loads the bitstream, the runner and the model over Ethernet with TFTP, then starts the
   runner (this record);
2. U-Boot loads the same files from the SD card;
3. Kria Ubuntu or PYNQ on the SD card, files copied over SSH, bitstream loaded with
   `xmutil loadapp` or a PYNQ overlay;
4. a network stack (lwIP) inside the runner.

## Decision

Use option 1: U-Boot from QSPI loads the files from a TFTP server on the laptop and starts the
unchanged bare-metal runner. The procedure is in
[`docs/howto/load-board-over-tftp.md`](../howto/load-board-over-tftp.md).

## Reasons

- The bare-metal runner (`sw/src`, `sw/drivers`) is kept; options 3 and 4 would mean rewriting
  the PS software or adding a network stack before the defense on 2027-01-05.
- Changing the bitstream or the runner only means copying a file into the TFTP folder; with the
  SD card (option 2) the card has to be taken out and written each time.
- Over gigabit Ethernet the model should load much faster than the 3 minutes over JTAG (to be
  measured).
- The same U-Boot script can later read the files from the SD card instead (`fatload` in place of
  `tftpboot`), so that the board starts on its own for the demo.

## Consequences

Known gaps, to close before the procedure works end to end (each is a TODO in the howto):

- **U-Boot features.** The U-Boot in the KV260 QSPI must have networking, `tftpboot` and
  `fpga load`. Not yet checked on the board.
- **Exception level.** The runner turns the MMU and the caches on only at EL3 (`mmu_init` in
  `sw/src/mmu.c` returns early otherwise, and `main` prints "not at EL3: MMU and caches off").
  U-Boot on Zynq UltraScale+ normally starts programs at EL2, so the runner would run uncached,
  and therefore slowly, until `mmu_init` supports EL2.
- **PS configuration.** Over JTAG, `psu_init` comes from our XSA. Through U-Boot the PS is set up
  by the Kria boot firmware in QSPI, so `pl_clk0` (100 MHz in `hw/bd/build_system.tcl`, feeding
  the MMCM that makes the 200 MHz design clock), the PS-PL isolation and the AXI ports HPM0_FPD
  and HP0_FPD must be checked under that firmware.
- **No JTAG at run time.** The console needs `CMD_SYNC` and `CMD_INDEX`, which
  `console_setup.py` sends over JTAG today. For a network-only start the runner must check the
  model image and index the chunks by itself at boot.
- **Host tools still use JTAG.** `check_model.py`, `rag_demo.py`, `bench.py` exchange data with
  the runner through the mailbox in DDR over JTAG (`sw/host/tpu_jtag.py`). They keep working with
  the micro-USB cable on J4, which carries both JTAG and the UART.
- The JTAG flow stays as it is and remains the fallback.

## Affected files

- `docs/howto/load-board-over-tftp.md` (new)
- To change when the gaps are closed: `sw/src/mmu.c`, `sw/src/main.c`, a new host script that
  writes the TFTP files, `sw/README.md`
