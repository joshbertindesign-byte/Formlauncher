#!/bin/bash
# run_part.sh PART "sheet.pdf" [nScans]  -> src/outlines/PART.json
cd "$(dirname "$0")/.."
S=${SHEETS:-/tmp/sheets}; mkdir -p "$S"
python -I tools/pdfloops.py "$2" "$S/$1.json" | head -1
node tools/fitcand.js "$S/$1.json" "$1" ${3:-4} src/outlines | grep -E "BEST|using"
