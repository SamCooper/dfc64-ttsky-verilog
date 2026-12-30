#!/usr/bin/env bash
# Build the FPGA image, build/out/coop128.fs, with a program in its ROM:
#   build/build.sh programs/hello.asm
set -euo pipefail

program="$(realpath "${1:-$(dirname "$0")/../programs/uart_a.asm}")"
cd "$(dirname "$(realpath "$0")")/.."
bin=~/tools/oss-cad-suite/bin

build/make_rom.sh "$program"

$bin/yosys -p "read_verilog src/*.v ../src/*.v; synth_gowin -top coop128_fpga_full_harness -json build/out/coop128.json"
$bin/nextpnr-himbaechel --json build/out/coop128.json --write build/out/pnrcoop128.json --device GW1NR-LV9QN88PC6/I5 --freq 27 --sdc build/timing.sdc --vopt family=GW1N-9C --vopt cst=build/full_harness.cst
# --mspi_as_gpio: the flash pins are the FPGA's own configuration pins until this frees them
$bin/gowin_pack --mspi_as_gpio -d GW1N-9C -o build/out/coop128.fs build/out/pnrcoop128.json
