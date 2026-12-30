#!/usr/bin/env bash
# Simulate the whole FPGA test image with a flash disk, on the real Verilog:
#   programs/disk_label.asm with a good disk, a blank flash chip and a wrong label
#   programs/menu.asm, loading and running the programs in test/menu/programs/
# Exit status 0 = passed. Replaces build/out/rom.hex.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
source ../env.sh

out=build/out/sim_disk
mkdir -p $out
verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-style \
    --top-module coop128_fpga_full_harness -I../src --Mdir $out \
    src/*.v ../src/*.v test/bufg.v "$PWD/test/disk_sim.cpp" -o disk_sim > $out.log 2>&1 \
    || { cat $out.log >&2; exit 1; }

# The simulation reads build/out/rom.hex when it starts
build/make_rom.sh programs/disk_label.asm
echo "; no programs" > $out/empty.txt
build/make_disk.py $out/empty.txt -o $out/good.bin > /dev/null
sed 's/DISK 1/DISK 2/' $out/good.bin > $out/wrong.bin
$out/disk_sim $out/good.bin "PASS: this is a COOP128 disk"
$out/disk_sim - "FAIL: the disk label is missing"
$out/disk_sim $out/wrong.bin "FAIL: the disk label is missing"

build/make_rom.sh programs/menu.asm
build/make_disk.py test/menu/programs/disk.txt -o $out/menu.bin
$out/disk_sim $out/menu.bin "2 long" \
    "" "Run which program? " \
    "2/" "Hello from \$4500" \
    "" "Run which program? " \
    "1/" "Which key? " \
    "k" "k" \
    "" "Run which program? " \
    "7/" "There is no program with that number"
$out/disk_sim - "There is no disk"
