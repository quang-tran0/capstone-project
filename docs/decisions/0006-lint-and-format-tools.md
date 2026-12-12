# 0006. Lint and format tools for RTL, C and Python

- Date: 2026-12-12
- Status: Accepted
- Decided by: the team (requested by tienhwng)

## Context

The RTL already had two lint targets (`make lint` with Verible, `make lint-verilator`) and the C
code of `sw/` had `sw/.clang-format` and `sw/.clang-tidy`, but no target ran them. The Python
(`model/`, `sw/host/`, `docs/research/scripts/`) had no linter or formatter configured at all.
None of the RTL lint tools was installed on the maintainer's Windows machine.

The first runs showed:

- Verible: 152 findings, all style. 25 came from `parameter-name-style`, whose default wants
  CamelCase localparams while the RTL uses ALL_CAPS (`PRODUCT_WIDTH`); 12 from
  `generate-label-prefix`, which wants `g_`/`gen_` on generate labels while the RTL names them
  after what they hold (`row`, `col`, `lane`); 115 from `explicit-begin`.
- clang-format: every C file of `sw/` already follows `sw/.clang-format`.
- clang-tidy: about 80 warnings, most of them inherent to bare-metal code (fixed addresses,
  integer-to-pointer casts, several `uint32_t` arguments).
- Ruff at 100 columns: 126 findings in 43 files; `ruff format` would rewrite 37 of them.

## Decision

1. **Python: Ruff**, configured in `ruff.toml` at the repo root: 100 columns (as
   `.editorconfig`), Python 3.12, rules `E`, `W`, `F`, `I`, `B`, only `*.py`/`*.pyi` (Ruff 0.17
   would otherwise format the code blocks of the Markdown docs), `model/model_quant`, `temp` and
   `pretrained` excluded. `B905` (`zip()` without `strict=`) is not enforced: adding
   `strict=True` changes the behaviour of host code that can only be checked on the board. The
   literature-survey scripts in `docs/research/scripts/` are formatted but keep their logic as
   run for the survey (`E402`, `E731`, `E501` ignored there). Targets: `make lint-py` (check +
   format check), `make format-py` (rewrite).
2. **C: clang-format and clang-tidy** with the existing `sw/.clang-format` and `sw/.clang-tidy`.
   Targets: `make lint-c` (format check that fails on a difference, then clang-tidy of the runner
   with the include paths of the aarch64 cross compiler and of the host tools with those of the
   host compiler), `make format-c` (rewrite). On Windows the Makefile falls back to the LLVM that
   Visual Studio installs when `clang-format` is not on `PATH`.
3. **clang-tidy checks turned off** in `sw/.clang-tidy`, because they do not apply to this code:
   `clang-analyzer-core.FixedAddressDereference` and `performance-no-int-to-ptr` (the runner
   reaches registers, mailbox and DDR through fixed addresses),
   `bugprone-easily-swappable-parameters` (job and driver functions take several `uint32_t` of
   one meaning by design), `clang-analyzer-security.insecureAPI.DeprecatedOrUnsafeBufferHandling`
   (it asks for the C11 Annex K `*_s` functions, which glibc and newlib do not have),
   `bugprone-implicit-widening-of-multiplication-result` (index products such as row × stride
   are bounded by the model shapes and never reach 2^31; a cast on each of the 37 would only
   clutter bit-exact code). The other warnings were fixed, or suppressed with a `NOLINT` comment
   that gives the reason where they are false positives (a statement macro, two branches that
   differ only in their `asm`, `_POSIX_C_SOURCE`).
4. **Verible rules aligned with the RTL naming** in `config/.rules.verible_lint`:
   `parameter-name-style` set to ALL_CAPS for parameters and localparams, and
   `generate-label-prefix` turned off. The team had enabled `explicit-begin` on purpose, so it
   stays on, and the RTL and the SVA checkers were brought to it.
5. The lint targets **report**; they do not rewrite code. Formatting the existing code and
   fixing the findings was done in separate commits (2026-12-13), so that every target passes.

## Reasons

- Ruff replaces flake8, isort and black with one fast tool and one config file; it installs
  without Python (`scoop install ruff`, `uv tool install ruff`, distribution packages).
- The C configs existed already and the code already followed the format, so only the targets
  were missing.
- Changing the naming rules costs nothing; renaming the RTL instead would be an RTL change, which
  needs a post-route run for every block (`CLAUDE.md`), and the generate labels appear in the
  hierarchical paths used by the tests.
- The turned-off clang-tidy checks gave only noise on this code; keeping them would hide the
  warnings worth reading.

## Consequences

- Since 2026-12-13 every target passes: `make lint` (Verible) with no finding, `make lint-py`
  with no finding and every file formatted, `make lint-c` with no clang-tidy warning.
- The 81 `explicit-begin` findings of `hw/rtl/` (12 files) were fixed by adding `begin`/`end`
  only. Checks: without `begin`/`end` and whitespace the token streams of all 12 files equal the
  old ones; the post-synthesis netlists of the 12 blocks are structurally identical (cells,
  connections, LUT truth tables); the xsim regression gives the same result per run before and
  after; and `make synth` was run for every touched block (results in `docs/hw/`). The 34
  findings of `hw/sva/` (simulation only) were fixed the same way.
- The C changes (assignments moved out of `if` conditions, an explicit cast, a bounds guard in
  the console, `fclose` on the error paths of the host tools) keep the host tests bit-exact
  (`test_minilm.py`, with and without `--cpu`, and `test_tokenizer.py`); the runner builds with
  `-Werror`.
- New code must keep the targets clean; run them before committing.
- Verilator and Icarus are still missing on Windows (see the guide); `make lint-verilator` and
  `make lint-rtl` need them. The Vivado elaboration of 0002 (`xvlog` + `xelab`) covers the
  compile check meanwhile.
- Tool setup: [docs/howto/lint-tools.md](../howto/lint-tools.md).

## Affected files

- `ruff.toml`
- `Makefile` (targets `lint-py`, `format-py`, `lint-c`, `format-c`)
- `sw/.clang-tidy`, `sw/src/*.c`, `sw/host/*.c` (fixes)
- `config/.rules.verible_lint`
- `hw/rtl/` (12 files), `hw/sva/` (2 files): `begin`/`end` only
- every tracked `*.py` (format and fixes)
- `CLAUDE.md` (Commands)
