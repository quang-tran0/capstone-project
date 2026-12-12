# How-to guides

Step-by-step procedures that took effort to get right and that another member, or an agent on
another machine, must be able to redo from the file alone: board bring-up, the Vivado block
design, loading a bitstream, tool and environment setup, workarounds for tool bugs.

Decisions (what was chosen and why) go in [`docs/decisions/`](../decisions/README.md); hardware
specs in [`docs/hw/`](../hw/00%20-%20Hardware%20Index.md). Link to them instead of copying.

## Naming

`<topic>.md` in kebab-case, for example `load-bitstream-sd-card.md`.

## Index

| Guide | Covers |
| --- | --- |
| [load-board-over-tftp](load-board-over-tftp.md) | U-Boot loads bitstream, runner and model over Ethernet (TFTP); not yet verified on the board |
| [lint-tools](lint-tools.md) | Install Verible, Ruff, clang-format/clang-tidy; run `make lint`, `lint-c`, `lint-py`; Icarus and Verilator status on Windows |
| [host-baselines](host-baselines.md) | CPU and GPU baselines on a host: environments (CPU, CUDA), idle machine, `sweep.py laptop` / `gpu`, chart data |

Add a row here in the same commit as the new guide.

## Template

```markdown
# <What this guide achieves>

- Last verified: YYYY-MM-DD, by <who>, on <machine / OS>
- Tools: <name and exact version of each tool, board image, Python packages>

## Before you start

What must already be in place (files, hardware, access) and where to get it.

## Steps

1. <Exact command or action, with the folder it is run from.>
   Expected result: <what you should see>.
2. ...

## Check that it worked

How to confirm the result (a command and its expected output).

## Problems met and fixes

| Symptom | Cause | Fix |
| --- | --- | --- |

## Related

Links to decisions, specs or other guides.
```

Do not put passwords, keys, tokens or personal data in a guide.
