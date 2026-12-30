#!/usr/bin/env bash
# Simulate the whole FPGA test image running programs/disk_label.asm, with a good disk, a blank flash
# chip and a wrong label. Exit status 0 = passed. Replaces build/out/rom.hex.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
source ../env.sh

out=build/out/sim_disk
mkdir -p $out
build/make_rom.sh programs/disk_label.asm
echo "; no programs" > $out/empty.txt
build/make_disk.py $out/empty.txt -o $out/good.bin > /dev/null
sed 's/DISK 1/DISK 2/' $out/good.bin > $out/wrong.bin
verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-style \
    --top-module dfc64_fpga_full_harness -I../src --Mdir $out \
    src/*.v ../src/*.v test/bufg.v "$PWD/test/disk_sim.cpp" -o disk_sim > $out.log 2>&1 \
    || { cat $out.log >&2; exit 1; }
$out/disk_sim $out/good.bin "PASS: this is a DFC64 disk"
$out/disk_sim - "FAIL: the disk label is missing"
$out/disk_sim $out/wrong.bin "FAIL: the disk label is missing"
