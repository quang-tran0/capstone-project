# 06. Checks before saying it is done

## Build

Run in `docs/report/`:

```bash
latexmk                         # -> HK261-DAGD1-579.pdf (submission, one-sided), aux files in build/
chktex -q -l .chktexrc main.tex # lint
```

Then check the log `build/HK261-DAGD1-579.log`:

```bash
grep -c '^!' build/HK261-DAGD1-579.log                 # must be 0
grep -i 'undefined' build/HK261-DAGD1-579.log          # no undefined reference or citation
grep 'Overfull' build/HK261-DAGD1-579.log              # no new overfull box
grep -i 'warning' build/HK261-DAGD1-579.blg            # no BibTeX warning
```

`latexmk` returning 0 is not enough: read the log.

After changing the layout, header, footer or chapter tabs, also build the two-sided print version
(`REPORT_PRINT=1 latexmk`, or `make report-print` at the repo root; output
`HK261-DAGD1-579-print.pdf`, log in `build/print/HK261-DAGD1-579-print.log`) and check that log
the same way.

## Look at it

After changing the layout, cover, header, footer, font, a figure or a table, render the pages
concerned to PNG and look at them:

```bash
pdftoppm -r 70 -png -f <page> -l <page> HK261-DAGD1-579.pdf <temporary folder>/page
```

Check: nothing overflows the margins, header and footer as in `02-appearance.md`, correct page
numbers (Roman in the front matter, `Page x/y` in the main part), complete table of contents.
`HK261-DAGD1-579.pdf` has no blank page; in `HK261-DAGD1-579-print.pdf` chapters open on odd
pages.

## Content checklist

- [ ] Every number has a source in the repo and matches its current source (`01-integrity.md`)
- [ ] Every `\cite` points to a verified document, for what that document says
- [ ] No details about people that the team has not provided
- [ ] Only the long chapters (4–6) have an opening and a summary paragraph; each table and
      figure has a lead-in sentence and a `\cref` (`03-writing-style.md`)
- [ ] American spelling, terms as in the term table
- [ ] Abbreviations declared in `abbreviations.tex` and used with `\ac`
- [ ] No presentation decision changed without the team's approval
- [ ] Any new lasting request has been written into the matching guideline
- [ ] No forgotten `\todo`/`\note`. Those left on purpose are listed in the reply.

## Reporting the result

In the reply to the person who asked, state:

- Which files were changed and what changed (briefly).
- Build result: errors, remaining warnings, which pages were rendered and looked at.
- What is still missing or needs a team decision.
- Which step could not be done, and why. Never say "checked" without having run it.

## Commit

Commit only when asked. Commits carry the repo owner's name, with **no** `Co-Authored-By` or AI
attribution line. Do not commit `build/` or `*.synctex.gz`.
