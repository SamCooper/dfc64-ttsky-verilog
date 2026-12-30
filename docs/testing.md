# Testing S6502C

The tests use [cocotb](https://www.cocotb.org) (Python) with Icarus Verilog. They drive and observe
only the real Tiny Tapeout pins (`ui_in`, `uo_out`, `uio_in`, `uio_out`, `uio_oe`, `clk`, `rst_n`,
`ena`), never internal signals, so the same suite runs against the RTL and the gate-level netlist.

## Running the tests

```sh
source env.sh                  # OSS CAD Suite, plus the project's Python packages
make -C test                   # every suite
```

`make` first regenerates `src/s6502c_control_unit.v` if its sources have changed (see
[Development](development.md#the-control-unit-generator)), then compiles the RTL and runs every module
in `COCOTB_TEST_MODULES` in `test/Makefile`. `make` exits with success even when tests fail, so
check the summary at the end or `test/results.xml`.

| To run | Command (from `test/`) |
|:--|:--|
| One suite | `make COCOTB_TEST_MODULES=test_interrupts` |
| One test | `make COCOTB_TEST_MODULES=test_assembly COCOTB_TESTCASE=test_lda_imm` |
| The address register model unit tests | `python -m pytest test_counters.py` |
| Gate-level simulation | see [below](#gate-level-simulation) |

Waveforms are written to `test/tb.fst`. Open them with `gtkwave tb.fst tb.gtkw` or `surfer tb.fst`.

## What the suites cover

| Module | Covers |
|:--|:--|
| `test_bus.py` | The bus protocol in [`features/bus_latching.feature`](../test/features/bus_latching.feature): loading the low and high bytes of the external address register, and writing and reading memory |
| `test_assembly.py` | The instruction set: one program per opcode and addressing mode in `test/asm_tests/` (153 programs) |
| `test_interrupts.py` | IRQ and NMI in [`features/interrupts.feature`](../test/features/interrupts.feature): one program per scenario in `test/irq_tests/` |
| `test_counters.py` | The address register model (plain pytest, no simulator) |

The models of the external hardware are in `test/mocks/`:

* `latch_163.py`: the external address register, acting on `LOAD_L_n`, `LOAD_H_n`, `ADDR_INC` and
  `ZP_CLR_n` at the rising clock edge. It models the support board's implementation, four cascaded
  74x163 counters, including their priority (clear, then load, then count).
* `sram.py`: 64 KB of memory addressed by the address register. It drives `uio_in` while `MEM_OE_n` is low and
  stores the byte on `uio_out` when `MEM_WE_n` rises. It records every read and write.

The tests don't model an address decoder: the whole 64 KB is one memory, with ROM loaded at `$C000`.

## How the program tests work

`test_assembly.py` and `test_interrupts.py` share the runner in `test/asm_harness.py`. Each test is a
pair of files with the same name, for example `adc_zp_x.asm` and `adc_zp_x.json`:

* **`.asm`**: a 6502 program that runs one instruction (one opcode in one addressing mode) through
  several cases and stores the outcome of each case in RAM.
* **`.json`**: every non-zero byte of RAM (`$0000`–`$BFFF`) after the program finishes, as
  `"0xADDR": "0xVAL"` pairs.

The harness assembles the `.asm` with `tools/vasm/vasm6502_oldstyle -Fbin -dotdir` (or `$VASM`),
loads the binary as ROM at `$C000`, releases reset and runs until the program reaches its end loop.
It then checks that:

* **RAM (`$0000`–`$BFFF`)** matches the `.json` exactly. Any byte not listed must be `$00`, so a stray
  write anywhere is caught.
* **ROM (`$C000`+)** still matches the loaded binary.

Registers and flags aren't checked directly: the tests store them to RAM. Cycle timing, dummy reads
and the order of bus accesses aren't checked either.

Assembly test names are `<mnemonic>_<mode>`, using the mode suffixes `imm`, `zp`, `zp_x`, `zp_y`,
`abs`, `abs_x`, `abs_y`, `ind_x`, `ind_y`, `ind` and `acc`. Instructions with only one mode use the
plain mnemonic (`tax`, `bcc`, `brk`). The cocotb test is named `test_<name>`.

### Header fields

Every `.asm` starts with a comment block. Tools read the first four lines, so their format is fixed:

| Line | Example | Read by | Meaning |
|------|---------|---------|---------|
| `; Target:` | `; Target: vasm6502_oldstyle` | people | Assembler the source is written for |
| `; Test:` | `; Test: ADC zeropage,X ($75)` | `sim6502.py` | Instruction and mode under test. The `($XX)` opcode tells the tools which opcode to inject faults into |
| `; Cycles:` | `; Cycles: 142` | harness | 6502 cycles from the first instruction to the first fetch of the end loop, counted by the reference model, not including the 7-cycle reset |
| `; Done:` | `; Done: $C05A` | harness | Address of the `done: jmp done` end loop |

The rest of the header describes what the test checks, the result layout and the initial status.
`Cycles` and `Done` come from the reference model. Don't edit them by hand.

### End of test and timeout

* **End:** the test ends when the memory model has seen **two** reads of the `Done` address. The first
  can be a dummy read by the 1-byte instruction just before `done:`, made before that instruction's own
  write. The second is the loop fetching itself again, so every write has finished by then.
* **Budget:** each test gets `(Cycles + 7 + 2×3) × ASM_CLOCKS_PER_CYCLE × 2` clocks
  (`ASM_CLOCKS_PER_CYCLE` defaults to 8). Running out is a failure, and the message lists the last 16
  addresses read.

### Results and this report

After every assembly test the harness merges the result into `test/asm_results.json`, then runs
`test/update_report.py`, which updates the [opcode coverage report](opcode-coverage.md):

* **Done cells:** `[x]` for a pass, `[!]` for a fail. Rows whose test hasn't run keep their mark.
* **Counts:** the Summary, Addressing Modes and per-instruction Progress lines are recounted.
  Percentages round down, so 100% means every entry is done.
* **S6502C Cycles:** filled from `src/opcode_cycles.json`.
* **Results block:** the latest totals and a table of failing tests.

Rows are matched to tests through the `.asm` link in the Test Case column, so keep the links in place.
Results are merged, so running one test updates only its row. Delete `asm_results.json` to start
again. Interrupt results go to `test/irq_results.json` and don't appear in the report.

| Variable | Effect |
|:--|:--|
| `ASM_TEST_DIR` / `IRQ_TEST_DIR` | Directory of programs to run (default `asm_tests` / `irq_tests`) |
| `ASM_RESULTS_FILE` / `IRQ_RESULTS_FILE` | Where to write results |
| `ASM_UPDATE_REPORT=0` | Record results without touching the report |
| `ASM_CLOCKS_PER_CYCLE` | Timeout budget, in S6502C clocks per 6502 cycle |
| `IRQ_NMI_PULSE_CLOCKS` | Length of an `@nmi` pulse (default 2) |
| `VASM` | Path to the assembler |

To rebuild the report from an existing results file, run `python3 test/update_report.py`.

## Writing and regenerating assembly tests

The instruction tests are generated. Make lasting changes in the generator, not in the `.asm` files.

* `python3 test/asm_tests/tools/gentests.py [name ...]` regenerates every test, or the named ones. It
  runs each program on the reference model to fill in the `Expect` comments, the pre-seeds, `Cycles`,
  `Done` and the `.json`. It also checks that the test catches the injected CPU faults it applies to.
* `python3 test/asm_tests/tools/sim6502.py --stamp --write-json <file>.asm` updates `Cycles`, `Done`
  and the `.json` of a test edited by hand.
* `python3 test/asm_tests/tools/sim6502.py test/asm_tests/*.asm` reports how many injected faults each
  test catches, and exits with code 1 if any are missed.

`sim6502.py` is an NMOS 6502 reference model. It reads its opcode table from the coverage report.

### Program conventions

* **Layout:** code starts at `$C000`. The vectors at `$FFFA` point NMI and IRQ/BRK at `done` (`brk` has
  its own handler) and reset at `reset`. The program ends in `done: jmp done`.
* **Prologue:** `ldx #$FF` / `txs` sets the stack pointer, which reset leaves undefined.
  `lda #$45` / `pha` / `plp` sets C=1, V=1, I=1 and D=0, so the test also shows that instructions that
  shouldn't change C and V leave them alone.
* **Cases:** each starts with `; --- Case n: … ---`. A case typically sets an index register, runs the
  instruction under test, stores the result, then runs `PHP`.
* **Result layout:** results go to `$0300` upwards, one byte per case. Status bytes from `PHP` go down
  from `$01FF`. Some tests also record SP at `$0310` upwards.
* **`Expect` comments:** `; Expect $5A` (a result at `$03xx`) or `; Expect $75 at $01FF` give the value
  the line writes on a correct CPU.
* **Zero results:** a location that should end up `$00` is first seeded with `$FF`, so a missing write
  is caught.
* **Traps:** distinct non-zero values sit where a faulty CPU would read by mistake (no zero-page wrap,
  lost carry into the high byte, dropped high byte). The `Expect` comment names them, for example
  `Expect $A5 ($99 = wrap failed)`.
* **Wrong-path markers:** in branch and jump tests, every path the CPU shouldn't take stores `$EE` (or
  `$E2` for a specific known bug, such as `JMP` indirect without the NMOS page bug).
* **Dependencies:** the tests rely on `LDA/LDX/LDY #`, `STA/STX/STY`, `TXS`, `PHA`, `PLP`, `PHP` and
  `JMP`. Get those passing first.

### Assumed CPU behaviour

The expected results follow the **NMOS 6502**, except that the `JMP ($xxFF)` page-wrap bug is fixed:

* **`JMP` indirect:** `JMP ($xxFF)` takes its high byte from the next page; the NMOS bug (high byte from `$xx00`) must be absent.
* **`BRK`:** doesn't clear D. It pushes PC+2 and the status with B set, and sets I.
* **`PHP`/`BRK`:** the pushed status always has B (bit 4) and bit 5 set. `PLP` and `RTI` ignore those
  bits.
* **Decimal mode:** not supported. `ADC` and `SBC` ignore D and always do binary arithmetic.

## Interrupt tests

Interrupt tests mark the instructions where the interrupt pins change with a comment. The pins are
active low: `ui_in[0]` is `IRQ_n` and `ui_in[1]` is `NMI_n`.

| Marker      | Effect                                                    |
| :---------- | :-------------------------------------------------------- |
| `@irq`      | `IRQ_n` low (held until `@irq_off`)                       |
| `@irq_off`  | `IRQ_n` high                                              |
| `@nmi`      | `NMI_n` low for `IRQ_NMI_PULSE_CLOCKS` clocks (default 2) |
| `@nmi_low`  | `NMI_n` low (held)                                        |
| `@nmi_high` | `NMI_n` high                                              |

```
wait:   jmp wait        ; @irq
irq:    php             ; @irq_off
```

* A marker fires once, on the **first bus read** of its instruction's address. The pin changes on the
  next falling clock edge. `@irq +3` delays the change by 3 clocks.
* The first read includes dummy reads: a 1-byte instruction or a taken branch may read the next address
  early. Don't put a marker straight after one unless the result is the same either way.
* S6502C and the 6502 take different numbers of clocks per instruction, so write tests whose result
  doesn't depend on which instruction boundary takes the interrupt. Raise it on a `jmp wait` loop (the
  pushed PC is then always `wait`) and leave the loop by patching the stacked return address in the
  handler.
* On a failure the message lists each marker and the clock it fired at, or NEVER FIRED.

The reference model reads the same markers (it ignores `+N` delays) to produce the `.json` and the
`; Cycles:` / `; Done:` lines:

```sh
python3 test/asm_tests/tools/sim6502.py --stamp --write-json test/irq_tests/*.asm
```

## Gate-level simulation

1. Harden the design (with the Tiny Tapeout GitHub action, or LibreLane locally).
2. Copy the final netlist, `final/pnl/tt_um_samcooper_s6502c.pnl.v` in the run directory (for a local
   run, `runs/wokwi/`), to `test/gate_level_netlist.v`.
3. With `PDK_ROOT` pointing at the Sky130 PDK, run `make -C test -B GATES=yes`.

## Lint and hardening checks

```sh
verilator --lint-only -Wall -Wno-DECLFILENAME -Isrc src/*.v
tools/harden_checks.sh                   # lint and generic synthesis, as the gds action runs them
PDK_ROOT=~/pdk tools/harden_checks.sh    # also map to sky130_fd_sc_hd cells
```

`harden_checks.sh` writes its output to `runs/local_checks/` and exits non-zero if any check fails.

## Continuous integration

GitHub Actions in `.github/workflows/`:

* `test.yaml` runs `make` in `test/` and fails if `results.xml` records any failure.
* `gds.yaml` hardens the design with the Tiny Tapeout flow.
* `docs.yaml` checks that the generated docs are up to date (`python3 docs/build_docs.py --check`).
* `fpga.yaml` is the Tiny Tapeout template's iCE40 workflow. It only runs when started by hand, and
  isn't used for the Tang Nano prototype.
