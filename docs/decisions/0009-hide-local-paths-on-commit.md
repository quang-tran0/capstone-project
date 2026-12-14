# 0009. Hide local paths automatically on every commit

- Date: 2026-12-14
- Status: Accepted
- Decided by: the team (requested by tienhwng)

## Context

Decision 0008 hides the checkout path in the Vivado reports, but only those two Vivado scripts
do it. Other tools also write absolute paths into files that get committed: Python warnings in
the measurement logs of `results/` (`C:\Users\<user>\...\sw\host\bench.py:112: ...`), JSON
written on Windows (`C:\\Users\\...`), reports made by hand in the Vivado GUI. Hiding them by
hand before each commit is easy to forget. The paths name the user's home folder (the account
name). The team wants this done automatically from now on, without rewriting the paths that
are already in the history.

## Decision

1. A git pre-commit hook, `.githooks/pre-commit`, rewrites every staged text file before the
   commit is made. In each one:
   - the absolute path of the checkout becomes `<repo>`;
   - then the user's home folder (`$HOME`) becomes `~`;
   - in every spelling a tool may write on that machine: `C:/Users/x`, `C:\Users\x`,
     `C:\\Users\\x` (escaped, as in JSON), `/c/Users/x` (Git Bash, MSYS2), `/home/x`;
     matched without regard to case.
   Both the staged content and the working file are rewritten, so the tree stays clean after the
   commit. Binary files are skipped. A home folder with fewer than two path components (`/`,
   `/root`) is not replaced, so that the hook can never rewrite every slash of a file.
2. Only the paths of the machine that commits are replaced. Example paths of other machines in
   the text (for example in this record) are left alone, and so are host names: decision 0007
   wants the host in the report headers.
3. The hook is enabled with `git config core.hooksPath .githooks`. The root `Makefile` sets it the
   first time `make` runs in a clone, unless the user has set another `core.hooksPath`.
4. History is not rewritten. Paths already committed stay in the earlier commits.

## Reasons

- A hook runs for every commit, from every tool (command line, VS Code, an agent), so nobody has
  to remember a step.
- Replacing only the committing machine's own paths, exact strings and not a pattern, avoids
  changing text that merely talks about paths.
- `<repo>` and `~` keep the files readable: a path still shows where a file sits in the repo.
- Not chosen: a git clean filter (`.gitattributes`). It also needs a per-clone `git config`, it
  runs on every `git add` and `git diff`, and a filter that fails can block every checkout.
- Not chosen: a CI check that rejects such paths. It finds them only after the push, when the
  path is already public.
- Not chosen: rewriting history (`git filter-repo` and a force push). Every member would have to
  clone again; the team accepted that the old paths stay.

## Consequences

- Run `make` once after cloning, or `git config core.hooksPath .githooks`. A clone without the
  hook commits paths as before; `git config core.hooksPath` shows whether it is enabled.
- `git commit --no-verify` skips the hook; `CLAUDE.md` already forbids skipping hooks.
- The hook needs bash and perl, which Git for Windows, Linux and macOS provide. On Windows it uses
  `cygpath` (part of Git for Windows) to compute the other spellings.
- Raw measurement output in `results/` loses only the path prefix of its lines; the numbers do
  not change.
- Decision 0008 still applies: the Vivado scripts hide the path when the reports are written, and
  the hook catches whatever is left.

## Affected files

- `.githooks/pre-commit` (new)
- `Makefile` (sets `core.hooksPath`)
- `.gitattributes` (`.githooks/*` kept with LF line endings)
- `CLAUDE.md` (section "Commits and pull requests" and the post-route rule)
