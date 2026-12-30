#!/usr/bin/env bash
# Simulate the whole FPGA test image running test/selftest/selftest.asm, and print its UART output.
#   test/run_selftest.sh        # CPU clock 3 times faster than on the board: under a minute
#   test/run_selftest.sh 12     # the board's own clock divider: several minutes
# Exit status 0 = the self-test passed. Replaces build/out/rom.hex.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
source ../env.sh

build/make_rom.sh test/selftest/selftest.asm
verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-style \
    --top-module coop128_fpga_full_harness -GDIV_MAX="${1:-3}" -I../src --Mdir build/out/sim \
    src/*.v ../src/*.v test/bufg.v "$PWD/test/selftest_sim.cpp" -o selftest_sim > build/out/sim.log 2>&1 \
    || { cat build/out/sim.log >&2; exit 1; }
build/out/sim/selftest_sim
