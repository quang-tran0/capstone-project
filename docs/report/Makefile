
# Convenience wrapper; all settings are in latexmkrc, so `latexmk` alone works the same
# on Linux and Windows. make -> HK261-DAGD1-579.pdf
.DEFAULT_GOAL := pdf

.PHONY: pdf watch clean
pdf:
	latexmk

watch:
	latexmk -pvc

clean:
	latexmk -C
