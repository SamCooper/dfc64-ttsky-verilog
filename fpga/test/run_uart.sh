#!/usr/bin/env bash
# Simulate the FPGA test image running programs/echo.asm, and test the UART in both directions:
# baud rate error, back-to-back characters, line noise and bad characters.
# Exit status 0 = passed. Replaces build/out/rom.hex.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
source ../env.sh

build/make_rom.sh programs/echo.asm
verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-style \
    --top-module coop128_fpga_full_harness -I../src --Mdir build/out/sim_uart \
    src/*.v ../src/*.v test/bufg.v "$PWD/test/uart_sim.cpp" -o uart_sim > build/out/sim_uart.log 2>&1 \
    || { cat build/out/sim_uart.log >&2; exit 1; }
build/out/sim_uart/uart_sim
