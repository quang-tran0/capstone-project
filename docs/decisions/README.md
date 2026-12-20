# Decision records

One short file per important decision: a design, interface, format, tool or team-rule choice, or
anything someone might later ask "why?" about. Each file lets a member, or an agent on another
machine, understand the decision and act on it without the chat in which it was taken.

## Naming

`NNNN-<topic>.md`: a four-digit sequence number (the next free one), then a few words in
kebab-case. Numbers are never reused or changed. When a decision is replaced, write a new record
and set the old one's status to `Superseded by NNNN`.

## Index

| No. | Decision | Status |
| --- | --- | --- |
| [0001](0001-spec-in-markdown.md) | Hardware specs in Markdown in `docs/hw/`; LaTeX draft removed | Accepted |
| [0002](0002-rtl-comment-only-changes.md) | Comment-only RTL changes need no new post-route run | Accepted |
| [0003](0003-pdf-name-group-code.md) | Report PDF named after the group code `HK261-DAGD1-579` | Accepted |
| [0004](0004-load-board-over-tftp.md) | Load the board over the network with U-Boot and TFTP, bare-metal runner kept | Accepted, not yet verified on the board |
| [0005](0005-aim-for-publication.md) | Develop the capstone into a research paper; novelty claims and paper data need records in `docs/research/` | Accepted |
| [0006](0006-lint-and-format-tools.md) | Ruff for Python, clang-format/clang-tidy for C, Verible rules aligned with the RTL naming; `make lint-py`, `lint-c` | Accepted |
| [0007](0007-record-synth-run-machine.md) | Every Vivado run writes `run_info.txt` (OS, CPU, threads, Vivado, commit) next to its reports; post-route numbers vary between machines | Accepted |
| [0008](0008-hide-checkout-path-in-reports.md) | The local checkout path in the `Command` line of committed Vivado reports becomes `<repo>` (`hide_repo_path` in `run_info.tcl`); the host name is kept | Accepted |
| [0009](0009-hide-local-paths-on-commit.md) | A pre-commit hook (`.githooks/pre-commit`, enabled by `make`) replaces this machine's checkout path by `<repo>` and home folder by `~` in every committed text file | Accepted |
| [0010](0010-q7-bare-metal-pynq-open.md) | Requirement Q7 is bare-metal C on the Cortex-A53; PYNQ is not a requirement of this phase; phase 2 question superseded by 0014 | Accepted (phase 1); phase 2 superseded by 0014 |
| [0011](0011-report-focus-on-accelerator.md) | The report is about the accelerator: other parts (PS software, RAG demo, host tools, CPU/GPU comparisons) are reported but briefly; no duplicate charts and tables; only common chart types | Accepted |
| [0012](0012-accuracy-target-on-public-benchmarks.md) | Q6 (cosine ≥ 0.998) is measured on public benchmarks and on the board sentences, not on a fixed set of 100 sentences; threshold unchanged | Accepted |
| [0013](0013-phase2-direction-and-schedule.md) | Phase 2: all encoder operators in the PL; energy per embedding (mJ/embedding, embeddings/J) as the measured output on public datasets; results by 2027-02-28 for a March 2027 paper, then report revision and supervisor feedback | Accepted |
| [0014](0014-phase2-software-on-pynq.md) | Phase 2: no fixed software platform, the best one for each task; PYNQ on Kria Ubuntu planned for the application (Python, with a C library for the time-critical parts); bare-metal runner kept for measurements and as fallback | Accepted |

Add a row here in the same commit as the new record.

## Template

```markdown
# NNNN. <Decision in a few words>

- Date: YYYY-MM-DD
- Status: Accepted | Superseded by NNNN
- Decided by: <the team / who asked>

## Context

What problem or question led to the decision; what was true at the time.

## Decision

What was chosen, stated so that it can be applied without the chat.

## Reasons

Why this option and not the alternatives that were considered.

## Consequences

What changes because of it: files, rules, commands; what to watch out for.

## Affected files

- `path/one`
- `path/two`
```
