#!/usr/bin/env bash
# Builds rapport.pdf from every chapter named NN-something.md. NN is the chapter number.
# Needs: pandoc, xelatex (texlive-xetex, texlive-lang-french), the Lato and DejaVu fonts.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for f in [0-9][0-9]-*.md; do
    n=$((10#${f%%-*}))
    # A missing chapter must not shift the numbers of the next ones
    printf "\\clearpage\\setcounter{section}{%d}\n\n" $((n - 1)); cat "$f"; echo
done > "$tmp/all.md"
# French typography: never start a line with : ; ? ! or a closing quote
perl -CSD -Mutf8 -pi -e 's/ ([:;?!»])(?=[\s*|]|$)/\x{a0}$1/g; s/« /«\x{a0}/g' "$tmp/all.md"
pandoc "$tmp/all.md" --metadata-file=metadata.yaml --resource-path=. --pdf-engine=xelatex -o rapport.pdf
echo "report/rapport.pdf: $(pdfinfo rapport.pdf | awk '/^Pages/{print $2}') pages"
