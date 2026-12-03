#!/bin/bash
# Tests the scan copier's logic on Linux with fake folders (a stand-in for the Windows file calls, test/shim/windows.h).
# It does NOT test real Windows behaviour (share sign-in, UNC paths, ODBC). Run from anywhere: bash copier-test.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; SRC="$HERE/../fp-scan-copy.c"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
gcc -O1 -DFP_TEST_SHIM -I"$HERE/shim" -w -o "$T/fpsc" "$SRC" -lm || exit 2
mkdir -p "$T/src/sub" "$T/dst" "$T/bin" "$T/lad"; cd "$T/bin"; cp "$T/fpsc" .
export FPTEST_EXE="Z:\\$(echo "$T" | sed 's#/#\\#g')\\bin\\fp.exe" LOCALAPPDATA="Z:$T/lad"
printf 'source=Z:%s\ndest=Z:%s\nstable_seconds=3\n' "$T/src" "$T/dst" | sed 's#/#\\#g' > fp-scan-copy.ini
pass=0; fail=0
ck() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1 (got [$2] expected [$3])"; fi; }
cd "$T/src"; for i in 1 2 3; do echo old$i > "OLD$i.png"; touch -d 2026-01-01 "OLD$i.png"; done
cd "$T/bin"
./fpsc --copy >/dev/null 2>&1; ck "copy without baseline refuses" "$?" "2"
./fpsc --init >/dev/null; sleep 1
cd "$T/src"; echo a > "V1 a.png"; echo aa > "V1 a.tls"; echo b > sub/"V2 b.png"; echo k > new.key; sleep 5; echo fresh > FRESH.png; cd "$T/bin"
./fpsc --copy >/dev/null
ck "new files copied, key and old ones not, fresh one waits" "$(cd "$T/dst" && find . -type f -not -path "./_state/*" | sort | tr '\n' ' ')" "./V1 a.png ./V1 a.tls ./sub/V2 b.png "
sleep 4; ./fpsc --copy >/dev/null; ck "fresh file copied once old enough" "$(ls "$T/dst" | grep -c FRESH)" "1"
ck "source untouched" "$(cd "$T/src" && find . -type f | wc -l)" "8"
echo "longer" > "$T/src/C.png"; echo x > "$T/dst/C.png"; sleep 5
out="$(./fpsc --copy | grep -c CONFLICT)"; ck "conflict reported once per run" "$out" "1"; ck "conflicting file not overwritten" "$(cat "$T/dst/C.png")" "x"
mv "$T/dst" "$T/gone"; echo n > "$T/src/D.png"; sleep 5; ./fpsc --copy >/dev/null; ck "nothing sent while share is away" "$(ls "$T/gone" | grep -c '^D.png')" "0"
mv "$T/gone" "$T/dst"; ./fpsc --copy >/dev/null; ck "sent when share returns" "$(ls "$T/dst" | grep -c '^D.png')" "1"
ck "no partial files left" "$(find "$T/dst" -name '*.part' | wc -l)" "0"
# 0.3: status file, --status, exit codes, single-instance guard
ck "status file written locally (warning: the test leaves one conflict)" "$(grep -c '"status":  "warning"' "$T/lad/FpScanCopy/copier-status.json")" "1"
ck "status file copied to share _state" "$(ls "$T/dst/_state" 2>/dev/null | grep -c scanner-copy.json)" "1"
./fpsc --status > "$T/st.json"; rc=$?; ck "--status healthy-or-attention exit is 0 or 1" "$([ $rc = 0 -o $rc = 1 ] && echo y)" "y"
ck "--status is JSON only" "$(head -c1 "$T/st.json")" "{"
ck "--status says setup done" "$(grep -c '"setupDone": true' "$T/st.json")" "1"
ck "--status not running when idle" "$(grep -c '"running": false' "$T/st.json")" "1"
mv "$T/dst" "$T/gone"; ./fpsc --copy >/dev/null; ck "exit 4 when share unreachable" "$?" "4"; ck "status error when share away" "$(grep -c '"status":  "error"' "$T/lad/FpScanCopy/copier-status.json")" "1"; mv "$T/gone" "$T/dst"
./fpsc --watch >/dev/null 2>&1 & W=$!; sleep 2
./fpsc --copy >/dev/null 2>&1; ck "second copy refused with exit 3" "$?" "3"
./fpsc --status | grep -q '"running": true'; ck "--status sees it running" "$?" "0"
kill $W 2>/dev/null; wait $W 2>/dev/null; sleep 1
./fpsc --copy >/dev/null 2>&1; rc=$?; ck "runs again after the first stopped (1 = the test's conflict, not 3)" "$rc" "1"
mkdir -p "$T/lad2"; (LOCALAPPDATA="Z:$T/lad2" ./fpsc --status >/dev/null); ck "--status exit 2 when not set up" "$?" "2"
echo "copier checks passed: $pass, failed: $fail"; [ "$fail" = 0 ]
