# Development notes

## Environment

The tools come from [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build), installed in
`~/tools/oss-cad-suite`: Icarus Verilog, Verilator, Yosys, nextpnr and the Gowin tools for the FPGA.
`source env.sh` puts them on the path and sets up Python.

The simulators embed OSS CAD Suite's own Python, so the test packages are installed into a
project-local directory:

```sh
source env.sh
pip3 install --target .pydeps -r test/requirements.txt
```

The 6502 assembler, `vasm6502_oldstyle`, is in `tools/vasm/`.

## How the design is made

The CPU is hand-written Verilog in `src/`, except for the control unit, which is generated (see
below). The project works test-first: the expected behaviour is written as a feature description in
`test/features/` and as cocotb tests, and the tests fail until the hardware does what they describe.
The tests are written with Claude Code acting as test engineer; the hardware is written by hand.

`src/s6502c_cpu.v` holds the top-level module, `tt_um_samcooper_s6502c`. The name is fixed by
`info.yaml`. Each Verilog file must also be listed under `source_files` in `info.yaml`, because the
Tiny Tapeout flow builds only the files listed there. The test Makefile compiles every `src/*.v`.

## The control unit generator

`src/s6502c_control_unit.v` holds the microcode ROM, the opcode dispatch table and the sequencer.
`src/gen_control_unit.py` generates it from:

| Input | Contents |
|:--|:--|
| `src/fragments/*.vfrag` | Fixed Verilog: header, parameters, sequencer and footer |
| `src/fragments/fixed_stages.json` | The fetch and decode stages at fixed microcode addresses |
| `src/opcode_stages.json` | The micro-instructions of every opcode, in ROM order |
| `src/s6502c_opcodes.v` | Opcode constants |
| Field table in the script | Every microword field, with its width and default value |

Each stage in the JSON lists only the fields that differ from the defaults. Adding a field to the
script's table widens the microword, the ROM entries and the output assigns together. Adding an
opcode to the JSON adds its ROM stages and its dispatch entry.

The generator also writes `src/opcode_cycles.json`, the clock count of every opcode, which fills the
S6502C Cycles column of the [opcode coverage report](opcode-coverage.md).

`make -C test` runs the generator before compiling whenever one of its inputs has changed. To run it
by hand: `python3 src/gen_control_unit.py`. Never edit `s6502c_control_unit.v` directly: the next run
overwrites it.

### A micro-instruction

Each stage takes one clock. A stage selects up to two source registers, an ALU operation and a
destination, plus optional flag updates, PC operations and bus strobes. Writing to the pseudo-registers
`REG_ALE`/`REG_AHE` loads the external address register, reading `REG_MEM` is a memory read, and writing `REG_MEM`
is a memory write. For example, `LDA $34` (zero page) after the fetch:

```json
{"id": "OP_LDA_ZP", "stages": [
  {"zp_clr_set": true, "read_reg_sel1": "REG_IR_L", "write_reg_sel": "REG_ALE"},
  {"uJump": "UJMP_FETCH", "flags_ctl_nz": "true", "read_reg_sel1": "REG_MEM", "write_reg_sel": "REG_A"}
]}
```

The first stage loads the operand into the low byte of the address register and clears the high byte. The second
reads memory into A, sets N and Z, and jumps back to the fetch.

## Documentation

`README.md` and `docs/info.md` (the Tiny Tapeout datasheet) are generated. Don't edit them directly.

* The content is in `docs/sections/*.md`. Each section is written once and can appear in both outputs.
* `docs/templates/README.md.in` and `docs/templates/info.md.in` choose which sections go where.
* Run `python3 docs/build_docs.py` to regenerate, or add `--check` to test that the outputs are current
  (the `docs` workflow runs the check).

Images go in `docs/`. Link to them relative to the section file (for example `../logo.svg`); the
script rewrites the paths for each output. The script also checks that every output pin named in
`info.yaml` appears in `docs/sections/pinout.md`.

The other pages in `docs/` (this one, [testing](testing.md), the [support board](support-board.md)
and the [opcode coverage report](opcode-coverage.md)) are ordinary Markdown, edited directly. The
coverage report's marks and counts are rewritten by the tests.
