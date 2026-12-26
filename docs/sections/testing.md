The tests are written in Python with [cocotb](https://www.cocotb.org) and simulated with Icarus
Verilog. They drive and observe only the real Tiny Tapeout pins, with Python models of the external
address register and memory on the other side, so the same tests run unchanged against the
gate-level netlist.

```sh
source env.sh          # OSS CAD Suite and the Python environment
make -C test           # regenerate the control unit, then run every suite
```

| Suite | What it checks |
|:--|:--|
| `test_bus.py` | Bus protocol: address loads, reads and writes against the address register and memory models |
| `test_assembly.py` | One 6502 program per opcode and addressing mode (151 programs). Each is assembled with vasm, run from ROM, and checked against the RAM contents a reference 6502 model produces |
| `test_interrupts.py` | IRQ and NMI timing, masking, nesting and level/edge behaviour, with the pins driven from markers in the test programs |
| `test_counters.py` | The address register model itself (plain pytest, no simulator) |

The latest pass/fail mark for every opcode is in the [opcode coverage report](../opcode-coverage.md),
which updates after each run. [Testing](../testing.md) covers running single tests, gate-level
simulation, writing and regenerating tests, and the reference model.

Lint with `verilator --lint-only -Wall -Wno-DECLFILENAME -Isrc src/*.v`. `tools/harden_checks.sh` runs the
lint and synthesis checks of the Tiny Tapeout hardening flow locally.
