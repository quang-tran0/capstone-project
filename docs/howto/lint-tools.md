# Install and run the lint and format tools

- Last verified: 2026-12-12, by tienhwng, on Windows 11 (Git Bash, scoop, Visual Studio 18)
- Tools: Verible v0.0-4318-g18044dc8, Ruff 0.17.7, clang-format / clang-tidy 22.1.3 (LLVM of
  Visual Studio 18), Vitis 2025.1 aarch64 toolchain (GCC 13.3.0), MinGW GCC (host compiler)
- Decision: [0006](../decisions/0006-lint-and-format-tools.md)

## Before you start

- GNU make and Git Bash (the root `Makefile` runs its recipes in Git Bash on Windows).
- For `make lint-c`: the Vitis 2025.1 aarch64 bare-metal toolchain (the one `sw/Makefile`
  uses) and a host C compiler named `cc` (MinGW on Windows, GCC or Clang on Linux).

## Steps

### Windows (scoop)

1. Verible and Ruff, from a terminal:

   ```bash
   scoop install verible ruff
   ```

   Expected: `verible-verilog-lint --version` prints `v0.0-4318-...` or later, `ruff --version`
   prints `ruff 0.17.x`.
2. clang-format and clang-tidy: no install needed if Visual Studio has the "C++ Clang tools for
   Windows" component; they are in
   `C:\Program Files\Microsoft Visual Studio\<version>\<edition>\VC\Tools\Llvm\x64\bin`, and the
   Makefile finds them there when they are not on `PATH`. Otherwise `scoop install llvm`.
3. Toolchain path: the Makefile assumes `C:/Xilinx/2025.1`. Elsewhere, pass
   `XILINX_ROOT=<folder>` (or `CROSS=<prefix of aarch64-none-elf-gcc>`).

### Linux

```bash
sudo apt install clang-format clang-tidy      # or your distribution's packages
pipx install ruff                             # or: uv tool install ruff
# Verible: release archive from https://github.com/chipsalliance/verible/releases, bin/ on PATH
```

The Makefile expects the Vitis toolchain under `~/Source/2025.1` (as `sw/Makefile`); pass
`XILINX_ROOT=` otherwise.

## Run

From the repo root:

```bash
make lint          # Verible, hw/rtl + hw/sva
make lint-c        # clang-format check, then clang-tidy of sw/
make lint-py       # ruff check + ruff format --check
make format-c      # rewrite: clang-format -i on sw/
make format-py     # rewrite: ruff format, then ruff check --fix
```

`format-*` change files: run them on a clean tree and commit the result on its own.

## Check that it worked

State on 2026-12-13, after the lint commits:

| Target | Result |
| --- | --- |
| `make lint` | exit 0, no finding |
| `make lint-c` | exit 0; clang-format clean; clang-tidy no warning |
| `make lint-py` | exit 0: `All checks passed!`, every Python file already formatted |

Before the fixes (2026-12-12): 115 `explicit-begin` findings, 126 Ruff findings with 37 files
not formatted, about 50 clang-tidy warnings.

## Problems met and fixes

| Symptom | Cause | Fix |
| --- | --- | --- |
| `scoop install iverilog` fails with `Hash check failed`, `Actual:` empty | Windows Defender flags the installer `iverilog-v14-20260804-x64_setup.exe` (bleyer.org) as "virus or potentially unwanted software" and removes it from the scoop cache | Not bypassed. Icarus is not installed on this machine; use a Linux machine or WSL for `make lint-rtl`, or the Vivado check of [0002](../decisions/0002-rtl-comment-only-changes.md) |
| `verilator` not found in scoop | No Windows package in the scoop buckets | Not installed. Options: Linux/WSL (`apt install verilator`), MSYS2 (`pacman -S mingw-w64-ucrt-x86_64-verilator`), or the OSS CAD Suite; none tried yet |
| `ruff format --check` reports Markdown files | Ruff 0.17 formats Python code blocks inside `.md` | `ruff.toml` sets `include = ["*.py", "*.pyi"]` |
| clang-tidy: `'stdint.h' file not found` | clang does not know the include paths of the aarch64 toolchain | `make lint-c` passes them, read from `aarch64-none-elf-gcc -E -v` |
| clang-tidy on `sw/host/*.c`: `'mm_malloc.h' file not found` | `--target=x86_64-w64-mingw32` without the GCC include directory | `make lint-c` passes every include directory of the host `cc` |
| `ruff check --fix` and `ruff format` also rewrote `docs/research/scripts/` | The survey scripts are Python files like the others | Kept: `ruff format` checks that the syntax tree is unchanged. Their remaining findings are ignored in `ruff.toml` instead of edited |
| A long string split by hand changes a message | Splitting inside an f-string replacement field, or dropping a space | Split only at a space outside `{...}` into two adjacent literals, and compare `ast.dump` of the file before and after |

## Related

- [0006: lint and format tools](../decisions/0006-lint-and-format-tools.md)
- `config/.rules.verible_lint`, `config/verilator.vlt`, `sw/.clang-format`, `sw/.clang-tidy`,
  `ruff.toml`, `.editorconfig`
