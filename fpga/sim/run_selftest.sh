#!/usr/bin/env bash
# Simulate the whole FPGA test image running programs/selftest.asm, and print its UART output.
#   sim/run_selftest.sh        # CPU clock 14 times faster than on the board: under a minute
#   sim/run_selftest.sh 54     # the board's own clock divider: several minutes
# Exit status 0 = the self-test passed. Replaces build/rom.hex.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
source ../env.sh

./make_rom.sh programs/selftest.asm
verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-style \
    --top-module dfc64_fpga_full_harness -GDIV_MAX="${1:-3}" -I../src --Mdir build/sim \
    *.v ../src/*.v sim/bufg.v "$PWD/sim/selftest_sim.cpp" -o selftest_sim > build/sim.log 2>&1 \
    || { cat build/sim.log >&2; exit 1; }
build/sim/selftest_sim
