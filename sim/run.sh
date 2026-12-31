#!/usr/bin/env bash
# Runs every testbench with GHDL. Without replay inputs (made by ml/replay.py) the small fixtures are used.
cd "$(dirname "$0")/.." || exit 2
[ -f sim/telem_replay.txt ] || cp sim/fixtures/* sim/
mkdir -p sim/work
opt="--std=08 --workdir=sim/work"
ghdl -i $opt rtl/*.vhd tb/*.vhd || exit 2
failed=0
for f in tb/tb_*.vhd; do
  tb=$(basename "$f" .vhd)
  if ghdl -m $opt "$tb" >/dev/null && ghdl -r $opt "$tb" --assert-level=error 2>&1 | grep -q TB_PASS; then
    echo "PASS $tb"
  else
    echo "FAIL $tb"; failed=1
  fi
done
exit $failed
