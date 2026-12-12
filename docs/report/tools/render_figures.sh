#!/usr/bin/env bash
# Render figures of docs/report/figures/ one by one, to check them as images.
#
#   tools/render_figures.sh                  every figure
#   tools/render_figures.sh pl_submodules    only these (names without .tex)
#
# Run from docs/report/. Output: build/figures/<name>.pdf and <name>.png
# (150 dpi). Prints each figure's width and flags figures wider than the
# text (160 mm). Needs pdflatex and pdftoppm (TeX Live on Windows ships
# pdftoppm; on Linux install poppler-utils). Drawing rules: guidelines/07-figures.md.
set -u
cd "$(dirname "$0")/.."

out=build/figures
mkdir -p "$out"
text_mm=160

if [ $# -eq 0 ]; then
  set -- $(ls figures/*.tex | sed 's|figures/||; s|\.tex$||')
fi

status=0
for name in "$@"; do
  if [ ! -f "figures/$name.tex" ]; then
    echo "$name: no figures/$name.tex"; status=1; continue
  fi
  if ! pdflatex -interaction=nonstopmode -halt-on-error \
       -output-directory="$out" -jobname="$name" \
       "\\def\\figname{$name}\\input{tools/figure.tex}" > "$out/$name.out" 2>&1; then
    echo "$name: LaTeX error, see $out/$name.log"; status=1; continue
  fi
  pdftoppm -r 150 -png -singlefile "$out/$name.pdf" "$out/$name"
  # Page width minus the 2 mm border on each side, in mm.
  width=$(pdfinfo "$out/$name.pdf" 2>/dev/null |
          awk '/Page size/ {printf "%.1f", $3 * 25.4 / 72 - 4}')
  over=$(awk -v w="$width" -v t="$text_mm" 'BEGIN {print (w > t) ? "  WIDER THAN TEXT" : ""}')
  echo "$name: ${width} mm${over} -> $out/$name.png"
done
exit $status
