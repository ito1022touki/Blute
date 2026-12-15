#!/bin/bash
# Runs every test in tests/SUITE.txt, one Godot process each.
# usage: GODOT=/path/to/godot tools/run_tests.sh [PREFIX]
#   results: /tmp/PREFIX_t_<test>.txt, summary /tmp/PREFIX_tests_all.txt (ends with DONE)
# A line "x.gd exit=0 bad=0" is a pass. test_hover.gd is timing-sensitive and
# can fail now and then on a busy machine: rerun it alone before believing it.
P=${1:-x}
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
for t in $(cat tests/SUITE.txt); do
  timeout 300 "$G" --headless --path . -s res://tests/$t > /tmp/${P}_t_$t.txt 2>&1
  c=$?
  f=$(grep -hE "FAIL|SCRIPT ERROR" /tmp/${P}_t_$t.txt | grep -vcE "FAIL(URE)?S:? 0")
  echo "$t exit=$c bad=$f"
done > /tmp/${P}_tests_all.txt
echo DONE >> /tmp/${P}_tests_all.txt
cat /tmp/${P}_tests_all.txt
