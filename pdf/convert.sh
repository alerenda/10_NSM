#!/bin/bash

cd ..
for file in *.md; do
    [ -f "$file" ] || continue

    echo "Converting $file..."

    pandoc "$file" -o "pdf/${file%.md}.pdf" \
        --pdf-engine=xelatex \
        -V geometry:margin=0.5cm \
        -V fontsize=8pt \
        -V documentclass=extarticle \
        -V papersize=a4 \
        -V mainfont="Arial" \
        -V monofont="Menlo" \
        -V linestretch=1.0 \
        --highlight-style=tango \
        -H pdf/clip.tex
done
