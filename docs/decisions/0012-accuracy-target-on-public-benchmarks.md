# 0012. Accuracy requirement measured on public benchmarks and on the board, not on a fixed set of 100 sentences

- Date: 2026-12-14 (recorded 2026-12-15)
- Status: Accepted
- Decided by: the team, during the review of the report before the defense

## Context

Requirement Q6 read: "Cosine similarity between the embeddings and those of PyTorch float32 is at
least 0.998 on a fixed set of 100 sentences." That set was never assembled. The accuracy was
measured instead on three other sets:

- 22 sentences of a Vietnamese retrieval example, golden model on the PC (D016);
- 18,506 sentences of two public multilingual benchmarks, STS-B multilingual and Tatoeba, golden
  model on the PC, which the board reproduces bit for bit (D014);
- 79 sentences run on the board: 76 chunks of a course chapter and 3 questions (D002, D012).

Where the threshold came from (git history):

- Commit `8d0697c` (2026-10-28), when the golden model became integer-only, measured 5 short
  Vietnamese sentences: per-token activation scales raised the cosine from 0.958 to 0.998
  (0.9983 to 0.9997).
- The design specification rev 0.2 (`2323252`, 2026-12-04) turned that level into requirement Q6
  and added "a fixed set of 100 sentences".

The threshold was therefore a result on short sentences, raised to a requirement. This explains
why long sentences do not all reach it: 21 of the 79 board sentences, all of 47 tokens or more,
stay between 0.995 and 0.998.

## Decision

- Q6 is measured on the public multilingual benchmarks and on the sentences run on the board.
  No separate set of 100 sentences is assembled.
- The threshold stays at 0.998. It is **not** lowered, and no percentage of sentences ("99 %") is
  added to the requirement.
- Results are reported per set, and the status of Q6 is "met on short sentences, not on long
  ones": at least 0.998 on 99.7 % of the 18,506 benchmark sentences and on all 22 sentences of the
  retrieval example; 21 of 79 board sentences below 0.998.

## Reasons

- The benchmarks are far larger than 100 sentences, public, multilingual and pinned to fixed
  revisions, so anyone can repeat the measurement.
- The board sentences are the only long sentences measured, so they must be part of the
  requirement for long sentences to count.
- The definition was changed **after** the measurements existed. Keeping the threshold unchanged
  and adding no percentage avoids setting the requirement to fit the results; the shortfall on
  long sentences is reported, not hidden.

## Consequences

- The report (chapters 1, 6, 7 and appendix B) and `docs/hw/05 - Verification Plan.md` no longer
  mention a set of 100 sentences.
- Phase 2 keeps the work on the error of long sentences (locate the operator whose error grows
  with length), not on assembling a sentence set.
- The report names requirements instead of coding them (Q1–Q9 in the specs stay as they are);
  see `docs/report/guidelines/03-writing-style.md`.

## Affected files

- `docs/report/sections/01-introduction.tex` (`tab:requirements`)
- `docs/report/sections/06-evaluation.tex` (`tab:req-status`)
- `docs/report/sections/07-conclusion.tex`
- `docs/report/appendix/b-test-plan.tex` (T17)
- `docs/hw/05 - Verification Plan.md`
