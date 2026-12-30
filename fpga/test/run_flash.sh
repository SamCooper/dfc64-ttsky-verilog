#!/usr/bin/env bash
# Test the flash reader, src/reg_flash.v, on its own against a model of the flash chip.
#   test/run_flash.sh                                       # all the tests
#   COCOTB_TEST_FILTER=read_block test/run_flash.sh         # only the tests whose names match
#   WAVES=1 test/run_flash.sh                               # also write build/out/sim_flash/reg_flash.fst
# Exit status 0 = passed.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
source ../env.sh

flash="${FLASH_V:-$PWD/src/reg_flash.v}"
[ -s "$flash" ] || { echo "$flash is missing or empty: its tests can't run until it is written" >&2; exit 1; }
mkdir -p build/out/sim_flash
rm -f build/out/sim_flash/results.xml
make --no-print-directory -C test/flash FLASH_V="$(realpath "$flash")"
# make succeeds even when a test fails, so look at the results
python3 -m cocotb_tools.check_results build/out/sim_flash/results.xml
