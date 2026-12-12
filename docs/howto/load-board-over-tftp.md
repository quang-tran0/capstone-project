# Load the board over the network with U-Boot and TFTP

- Last verified: **not yet verified on the board** (written 2026-12-12 from the repository;
  every step marked TODO still has to be tried and corrected)
- Tools: Vivado/Vitis 2025.1 (`bootgen`, `aarch64-none-elf-objcopy`), a TFTP server on the
  laptop, a serial terminal (`tio` or `picocom` on Linux, PuTTY on Windows)
- Decision: [0004](../decisions/0004-load-board-over-tftp.md)

The board boots from QSPI into U-Boot. U-Boot fetches the bitstream, the runner and the model
image from a TFTP server on the laptop, programs the PL, writes the files to DDR and starts the
bare-metal runner. No JTAG, no SD card. The JTAG flow (`make -C sw run`) stays as the fallback.

## Before you start

- Board: 12 V supply, micro-USB cable on **J4** (UART and JTAG), Ethernet cable to the laptop or
  to the same router.
- Built on the laptop:
  - `hw/bd/out/tpu_system.xsa` (`vivado -mode batch -source hw/bd/build_system.tcl`), which holds
    the bitstream;
  - `sw/build/tpu_runner.elf` (`make -C sw`);
  - Python environment `model/.venv` and the local model weights (the model image is built from
    the NumPy golden model).
- Nothing else may hold the UART: close `tio`/`picocom` sessions and `sw/host/*` scripts.

## Step 1: check that U-Boot can do it

Open the UART at 115200 8N1 (`tio -b 115200 /dev/ttyUSB1` on Linux; on Windows the matching COM
port in PuTTY). Power the board on and press a key at `Hit any key to stop autoboot`. At the
U-Boot prompt (read-only commands; never type `saveenv`, `sf erase`, `sf write`, `mmc write`):

```
version
bdinfo
printenv bootcmd
help fpga
help tftpboot
help go
```

Network, with a router (`dhcp`) or a direct cable (static addresses; give the laptop's Ethernet
port `192.168.10.1/24` first):

```
dhcp
# or
setenv ipaddr 192.168.10.2
setenv serverip 192.168.10.1

ping 192.168.10.1
```

Windows blocks incoming ping by default; allow it while testing (PowerShell as administrator),
and delete the rule afterwards:

```powershell
netsh advfirewall firewall add rule name="ICMP U-Boot" protocol=icmpv4:8,any dir=in action=allow
netsh advfirewall firewall delete rule name="ICMP U-Boot"
```

Expected result: `help fpga` and `help tftpboot` print their usage, and `ping` answers
`host 192.168.10.1 is alive`. If one of them is missing, stop here and record the output in
[0004](../decisions/0004-load-board-over-tftp.md): this U-Boot cannot do the network load.

TODO: paste the output of `version` and `bdinfo` here, and check in `bdinfo` that U-Boot does not
reserve memory inside `0x0100_0000`-`0x3000_0000` (the load and runner addresses below).

## Step 2: make the files for the TFTP folder

Make a folder for the TFTP server, for example `~/tftp/kv260/` (Linux) or `C:\tftp\kv260\`.

1. Bitstream in the format U-Boot's `fpga load` takes on Zynq UltraScale+ (a `.bit.bin` made by
   `bootgen`). From the repository root, on Linux:

   ```bash
   mkdir -p sw/build/tftp && cd sw/build/tftp
   unzip -o -j ../../../hw/bd/out/tpu_system.xsa '*.bit'
   echo 'all: { tpu_system.bit }' > bit.bif
   bootgen -arch zynqmp -image bit.bif -process_bitstream bin -w
   # -> tpu_system.bit.bin
   ```

   TODO: check the output name and that `fpga load` accepts it (otherwise try `fpga loadb` with
   the plain `.bit`).

2. Runner as a flat binary at its link address `0x1000_0000` (`sw/src/link.ld`):

   ```bash
   "$XILINX_ROOT/Vitis/gnu/aarch64/lin/aarch64-none/bin/aarch64-none-elf-objcopy" \
       -O binary sw/build/tpu_runner.elf sw/build/tftp/tpu_runner.bin
   ```

   TODO: check the size of `tpu_runner.bin`. If it is far larger than the code, a no-load section
   (for example the mailbox at `0x1080_0000`) was included; then copy only `.text`/`.data` with
   `-j`.

3. Model image and tokenizer tables, one file per DDR segment: the segments are the
   `(address, bytes)` pairs of `model_image.build(...)` plus `tokenizer_image.build()`, the same
   that `console_setup.py` writes over JTAG (DDR map in `sw/README.md`: `0x1F00_0000` model
   description and image header, `0x2000_0000` weights, `0x2200_0000` embedding tables,
   `0x2800_0000` LayerNorm and LUTs, `0x2C00_0000` tokenizer).

   TODO: write `sw/host/tftp_files.py`, which builds the image as `console_setup.py` does and
   writes each segment to `seg_<address>.bin`, plus the matching `tftpboot` lines of step 4 into
   `load.txt`. Writing the whole range `0x1F00_0000`-`0x2E00_0000` as one flat file
   (`model_image.write_file`) would also work but would send about 240 MB, gaps included.

Copy `tpu_system.bit.bin`, `tpu_runner.bin` and the segment files into the TFTP folder.

## Step 3: start a TFTP server on the laptop

Linux (dnsmasq as TFTP server only; run in a terminal, stop with Ctrl-C):

```bash
sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root="$HOME/tftp/kv260" \
    --interface=<ethernet-interface>
```

Windows: any TFTP server (for example Tftpd64) with its root folder set to `C:\tftp\kv260`, and
UDP port 69 allowed through the firewall.

TODO: record which server and settings worked.

## Step 4: load and start from U-Boot

At the U-Boot prompt (after `dhcp`, or `setenv ipaddr` / `setenv serverip` as in step 1):

```
tftpboot 0x01000000 tpu_system.bit.bin
fpga load 0 0x01000000 ${filesize}

tftpboot 0x1F000000 seg_1F000000.bin
tftpboot 0x20000000 seg_20000000.bin
# ... one line per segment, as listed in load.txt

tftpboot 0x10000000 tpu_runner.bin
go 0x10000000
```

Expected result: the runner prints `==== KV260 TPU runner ====` and the `tpu VERSION` line on the
UART, as with the JTAG flow.

TODO, the known gaps of [0004](../decisions/0004-load-board-over-tftp.md):

- If the runner prints `not at EL3: MMU and caches off`, it runs uncached and slowly; `mmu_init`
  in `sw/src/mmu.c` must learn to set up the MMU at EL2.
- If `tpu VERSION` reads 0 or the board hangs on the first TPU access, check `pl_clk0` and the
  PS-PL AXI ports under the Kria boot firmware (with JTAG they come from our XSA's `psu_init`).
- The console needs `CMD_SYNC` and `CMD_INDEX`, which `console_setup.py` sends over JTAG; for a
  network-only start the runner must do both by itself at boot.

## Step 5: start automatically at power-on

Once step 4 works by hand, put the commands into a U-Boot script on the TFTP server, so that one
command (or, later, `bootcmd`) runs everything:

```bash
mkimage -A arm64 -T script -C none -n "kv260 tpu" -d load.txt load.scr   # mkimage: u-boot-tools
```

```
tftpboot 0x00800000 load.scr
source 0x00800000
```

TODO: decide whether to store this in `bootcmd` with `saveenv`. That writes the U-Boot
environment in QSPI and changes how the board boots for everyone; agree with the team first and
record it as a decision.

## Check that it worked

The same checks as after the JTAG flow: the runner banner and self-test on the UART, then the
console answers a question (`:help`, then a question).

## Problems met and fixes

| Symptom | Cause | Fix |
| --- | --- | --- |
| *(none recorded yet)* | | |

## Related

- [Decision 0004](../decisions/0004-load-board-over-tftp.md)
- JTAG flow: `sw/README.md`, `sw/scripts/run_jtag.tcl`
- Block design and address map: `hw/bd/build_system.tcl`,
  [`docs/hw/01 - Interface.md`](../hw/01%20-%20Interface.md)
