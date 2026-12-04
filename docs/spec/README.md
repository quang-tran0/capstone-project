# Design specification (LaTeX)

Source of the MiniLM Accelerator design specification.

## Build

All build settings live in `latexmkrc`, so the same command works on Linux, Windows and macOS.
From the `docs/spec/` directory:

```
latexmk          # spec.pdf (auxiliary files go to build/)
latexmk -pvc     # rebuild on every save
latexmk -C       # remove spec.pdf and build/
```

On Linux, `make`, `make watch` and `make clean` do the same.

| OS | Install |
|---|---|
| Arch / CachyOS | `sudo pacman -S texlive-basic texlive-latex texlive-latexrecommended texlive-latexextra texlive-pictures texlive-science texlive-fontsrecommended texlive-binextra` |
| Ubuntu / Debian | `sudo apt install latexmk texlive-latex-extra texlive-pictures texlive-science` |
| Windows | [TeX Live](https://tug.org/texlive/windows.html) (includes Perl, which latexmk needs), or MiKTeX + [Strawberry Perl](https://strawberryperl.com/) |

VS Code: the LaTeX Workshop extension uses latexmk and picks up `latexmkrc`; open the
`docs/spec/` folder (or `main.tex`) and save to build.

Keep paths in `\input{...}` with forward slashes and without spaces; they work on every OS.

```
main.tex            document root: metadata (\docrev, \docstatus) and chapter order
preamble/           packages.tex, style.tex (page, header, TikZ styles), macros.tex
frontmatter/        title page, revision history
sections/           one file per chapter (01-introduction ... 08-implementation)
appendix/           open issues
figures/            one TikZ file per figure, included with \input{figures/<name>}
```

Conventions:

- `\sig{}`, `\reg{}`, `\param{}`, `\module{}`, `\file{}`, `\hex{}` for names; plain `_` works in text.
- `\planned` marks something not in RTL yet, `\tbd` / `\tbd[note]` something not decided.
  `grep -rn '\\tbd\|\\planned' docs/spec/` lists everything still open; also update `appendix/a-open-issues.tex`.
- Figures: every box carries only a short plain title ("GEMM Loader", "A Buffer"), not the RTL
  module name and no subtitle; arrow labels are one or two words. Module names, sizes and other
  details go in the text next to the figure. Register layouts and port/waveform diagrams keep
  their field and signal names.
- Register layouts: `\regfields{31/2/Reserved/rsvd, 1/1/ABORT/fldv, 0/0/EN/fldv}` followed by a
  `regtable` environment.
- On every revision: add a row in `frontmatter/revision.tex` and bump `\docrev` in `main.tex`.
- When a block changes status, update table `tab:status` in `sections/03-architecture.tex`.
