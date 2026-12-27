# FPGA board (Tang Nano 9K)

A Sipeed Tang Nano 9K (Gowin GW1NR-9) is used in two ways over the life of the project:

1. **Test image (now).** The FPGA runs the DFC64 CPU itself, together with models of all the support
   hardware, so it replaces the chip and the support board. This tests the CPU on real hardware before
   the ASIC is fabricated. The rest of this page describes this image.
2. **I/O and video board (planned).** Once the support PCB exists, the FPGA becomes the I/O and video card on
   the real chip's bus. See [I/O and video board](#io-and-video-board) at the end of this page.

## Folders

| Folder | Contents |
|:--|:--|
| `src/` | Verilog for the FPGA image |
| `build/` | Scripts that build, upload and connect to the image, and the pin and timing constraints. Everything they generate goes in `build/out/`, which isn't in git |
| `programs/` | Example 6502 programs to run on the image |
| `test/` | Simulations of the image, and the [self-test](#self-test) that runs on the board |

The commands on this page are run from `fpga/`.

## Test image

The CPU is the unmodified Verilog from the main [`src/`](../src/) folder. Everything that would be on the
support board is modelled in the FPGA around it, in `fpga/src/`:

| File | Role |
|:--|:--|
| `dfc64_fpga_full_harness.v` | Top level: clock divider, reset, address register, memory decode, and the CPU (`tt_um_samcooper_dfc64`) |
| `latch.v` | One byte of the address register (behaves like a pair of 74x163 counters, as on the support board), loaded by `LOAD_L_n`/`LOAD_H_n`, stepped by `ADDR_INC`, cleared by `ZP_CLR_n` |
| `ram.v`, `rom.v` | 16 KB RAM and 32 KB ROM (the ROM is loaded from `build/out/rom.hex`) |
| `mmio.v` | Memory-mapped UART registers |
| `uart.v`, `transmitter.v`, `receiver.v`, `baudrate.v` | 115200-baud UART on the 27 MHz board clock |
| `build/full_harness.cst` | Pin constraints |
| `build/timing.sdc` | Timing limit for the CPU clock, which is much slower than the board clock |

The CPU clock is divided down from the 27 MHz board clock (`DIV_MAX` in the harness; the default gives
about 245 kHz). Reset is held for a few CPU clocks after the board's reset button is released.
LED 0 shows the reset button.

### Memory map

This map differs from the [support board's](../docs/support-board.md): it decodes only A15 and A14.

| Address range | Device |
|:--|:--|
| `$0000`–`$3FFF` | RAM (16 KB) |
| `$4000`–`$7FFF` | I/O (UART registers at `$7F00`–`$7F03`) |
| `$8000`–`$FFFF` | ROM (32 KB), including the vectors |

| Register | Access | Meaning |
|:--|:--|:--|
| `$7F00` | write | Send a byte |
| `$7F01` | read | Bit 7 set while still sending; `$00` when ready |
| `$7F02` | read | Received byte; reading it frees the receive buffer |
| `$7F03` | read | Bit 7 set when a byte is waiting; `$00` when there is nothing |

### Building and running

```sh
source ../env.sh
build/build.sh programs/hello.asm    # assemble into the ROM, synthesise, place and route, pack
build/upload.sh                      # program the board with openFPGALoader (uses sudo)
build/monitor.sh                     # serial terminal at 115200 baud on /dev/ttyUSB1
```

`build.sh` uses `programs/uart_a.asm` when no program is given. A program must end with the three
vectors at `$FFFA`. `make_rom.sh` assembles it and works out where it starts from its size, so it
can start anywhere from `$8000` up. The assembler listing goes to `build/out/rom.lst`.

If the serial output is garbled, unplug the board, plug it back in and upload again. This happens when a
terminal program resets the port's speed on exit, which `monitor.sh` avoids with picocom's `--noreset`.

If nothing comes back on the first connection after a power cycle, the port was opened at its default 9600
baud. `monitor.sh` avoids this by setting the speed with `stty` first. With another terminal program, run
`sudo stty -F /dev/ttyUSB1 115200` before connecting.

`python3 build/fpga_summary.py report.txt` summarises a Yosys/nextpnr build log, and can compare it with a
saved good build (`--save`, `--compare`).

### Programs

| Program | Does |
|:--|:--|
| `programs/uart_a.asm` | Sends `a` forever: the simplest check that the CPU and UART run |
| `programs/hello.asm` | Sends a line of text once |
| `programs/echo.asm` | Echoes every character it receives |
| `programs/wozmon.asm` | The Woz Monitor (Apple 1), adapted to the UART registers: examine, deposit and run memory from a serial terminal |

### Self-test

`test/selftest/selftest.asm` runs all 153 instruction tests from the main `test/asm_tests/` folder on the board and checks the
RAM each one leaves behind. The IRQ and NMI tests aren't included, because they need the pins driven.
A run takes about 38 seconds. Build it with
`build/build.sh test/selftest/selftest.asm`, upload it, then start `build/monitor.sh` and press the board's reset
button to see a run from the beginning:

```
DFC64 self-test
1/153 adc_abs ok
2/153 adc_abs_x ok
...
153/153 tya ok
stray writes ok
RESULT: PASS, all 153 tests passed
```

* **A failed test** prints `FAIL` and up to four wrong bytes, such as `$0300 want 5A got 00`. The test's
  `.asm` says what is stored at each address.
* **A hang** leaves the name of the test that caused it as the last thing printed. The runner uses the CPU
  that it's testing, so a fault in a basic instruction can also stop it or garble its output.
* **`stray writes`** checks at the end that no test wrote to a part of RAM it shouldn't use.

The file is generated. After changing anything in the main `test/asm_tests/` or in
`test/selftest/runner.asm`, run:

```sh
python3 test/selftest/gen_selftest.py  # rebuild test/selftest/selftest.asm
python3 -m pytest test/selftest        # check it on the reference model, with injected faults
test/run_selftest.sh                   # run it on the real Verilog and decode the UART
```

`gen_selftest.py` moves the programs so that they share one ROM, and moves the few accesses above
`$3FFF`, where the FPGA has no RAM. The expected results come from the reference model and are checked
against each test's `.json`.

### UART test

`test/run_uart.sh` runs `programs/echo.asm` on the real Verilog in Verilator and checks that every character
comes back once, unchanged, with nothing extra. It covers power-up, back-to-back characters, a sender 3% fast
or slow, short glitches on the line, and characters with a bad stop bit. Run it after changing the UART or
`mmio.v`.

### Simulation

`test/tb.v` simulates the whole harness with Icarus Verilog, using a fast clock divider and a stand-in
for the Gowin `BUFG` primitive. It runs for 1 ms and writes `build/out/sim.fst`, with the CPU registers
added to the dump:

```sh
build/make_rom.sh programs/hello.asm
iverilog -g2012 -I../src -s tb -o build/out/sim.vvp test/tb.v src/*.v ../src/*.v
vvp build/out/sim.vvp -fst
```

## I/O and video board

The planned second use of the FPGA is as the I/O and video card on the
[support board](../docs/support-board.md): screen, drawing engine, keyboard, USB serial and flash disk. It is a
paper design, and nothing has been built or synthesised.

* **[Design](io-video-board.md):** display modes, drawing engine, program storage, resources, pins and build order.
* **[Registers](registers.md):** the register map, drawing commands and video memory layouts.
