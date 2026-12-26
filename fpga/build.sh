#!/usr/bin/env bash
set -euo pipefail

mkdir -p build img

# Program to put in the ROM, e.g. ./build.sh programs/hello.asm
./make_rom.sh "${1:-programs/uart_a.asm}"

~/tools/oss-cad-suite/bin/yosys -p "read_verilog *.v ../src/*.v; synth_gowin -top dfc64_fpga_full_harness -json build/dfc64.json"
~/tools/oss-cad-suite/bin/nextpnr-himbaechel --json build/dfc64.json --write build/pnrdfc64.json --device GW1NR-LV9QN88PC6/I5 --freq 27 --sdc timing.sdc --vopt family=GW1N-9C --vopt cst=full_harness.cst
~/tools/oss-cad-suite/bin/gowin_pack -d GW1N-9C -o img/dfc64.fs build/pnrdfc64.json