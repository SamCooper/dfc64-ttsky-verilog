# Tests of src/reg_flash.v on its own, with cocotb and Icarus Verilog. Run them with test/run_flash.sh.
# FLASH_V=path tests another version of the module.
SIM = icarus
TOPLEVEL_LANG = verilog
FLASH_V ?= $(CURDIR)/../../src/reg_flash.v
VERILOG_SOURCES = $(FLASH_V)
TOPLEVEL = reg_flash
COCOTB_TEST_MODULES = test_flash
COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps
SIM_BUILD ?= $(abspath $(CURDIR)/../../build/out/sim_flash)
export COCOTB_RESULTS_FILE = $(SIM_BUILD)/results.xml
export PYTHONDONTWRITEBYTECODE = 1

include $(shell cocotb-config --makefiles)/Makefile.sim
