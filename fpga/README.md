# FPGA board (Tang Nano 9K)

A Sipeed Tang Nano 9K (Gowin GW1NR-9) is used in two ways over the life of the project:

1. **Test image (now).** The FPGA runs the S6502C CPU itself, together with models of the rest
   of the COOP128's hardware, so it replaces the chip and the support board. This tests the CPU on real hardware before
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
| `coop128_fpga_full_harness.v` | Top level: clock divider, reset, address register, memory decode, and the CPU (`tt_um_samcooper_s6502c`) |
| `latch.v` | One byte of the address register (behaves like a pair of 74x163 counters, as on the support board), loaded by `LOAD_L_n`/`LOAD_H_n`, stepped by `ADDR_INC`, cleared by `ZP_CLR_n` |
| `ram.v`, `rom.v` | 32 KB RAM and 16 KB ROM (the ROM is loaded from `build/out/rom.hex`) |
| `reg_uart.v` | Memory-mapped UART registers |
| `reg_timer.v` | Performance counter |
| `reg_flash.v` | [Flash reader](disk-and-menu.md#flash-reader): reads the disk in the board's flash chip |
| `uart.v`, `transmitter.v`, `receiver.v`, `baudrate.v` | 115200-baud UART on the 27 MHz board clock |
| `build/full_harness.cst` | Pin constraints |
| `build/timing.sdc` | Timing limit for the CPU clock, which is much slower than the board clock |

The CPU clock is divided down from the 27 MHz board clock (`DIV_MAX` in the harness; the default gives
about 1.04 MHz, close to the slowest speed planned for the support board). Reset is held for a few CPU
clocks after the board's reset button is released.
LED 0 shows the reset button.

### Memory map

This follows the [support board's](../docs/support-board.md#memory-map), with only the I/O that the test image has.
The RAM has no banks:

| Address range | Device |
|:--|:--|
| `$0000`–`$7FFF` | RAM (32 KB) |
| `$9820`–`$9823` | UART registers |
| `$9860`–`$9864` | Flash reader registers |
| `$9870`–`$9877` | Performance counter |
| `$9B00`–`$9BFF` | Flash reader buffer |
| `$C000`–`$FFFF` | ROM (16 KB), including the vectors |

| Register | Access | Meaning |
|:--|:--|:--|
| `$9820` | write | Send a byte |
| `$9821` | read | Bit 7 set while still sending; `$00` when ready |
| `$9822` | read | Received byte; reading it frees the receive buffer |
| `$9823` | read | Bit 7 set when a byte is waiting; `$00` when there is nothing |
| `$9860`–`$9862` | read/write | Address in the flash, low byte first |
| `$9863` | write | `$01` reads 256 bytes into the buffer |
| `$9864` | read | Bit 7 set while reading, bit 6 set if the command failed |
| `$9870` | read/write | Counter control: `$05` clears and starts, `$00` stops, `$01` carries on |
| `$9874`–`$9877` | read | The count, 32-bit, low byte first |

These are at the same addresses as on the planned I/O and video board. See its
[register reference](registers.md#performance-counter-9870) for more on the counter. The test image counts only CPU
clocks, not microseconds.

### Building and running

```sh
source ../env.sh
build/build.sh programs/hello.asm    # assemble into the ROM, synthesise, place and route, pack
build/upload.sh                      # program the board with openFPGALoader (uses sudo)
build/monitor.sh                     # serial terminal at 115200 baud on /dev/ttyUSB1
```

`build.sh` uses `programs/uart_a.asm` when no program is given. A program must end with the three
vectors at `$FFFA`. `make_rom.sh` assembles it and works out where it starts from its size, so it
can start anywhere from `$C000` up. The assembler listing goes to `build/out/rom.lst`.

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
| `programs/menu.asm` | The [menu ROM](disk-and-menu.md#menu): lists the programs on the flash disk, and loads and runs them |
| `programs/disk_label.asm` | Prints the start of the flash disk: see [disk label test](#disk-label-test) |
| `programs/echo.asm` | Echoes every character it receives |
| `programs/disk/echo.asm`, `hello.asm`, `wozmon.asm` | The same programs, run from the [flash disk](disk-and-menu.md). To return to the menu, press Esc in `echo`, and type `FF00R` in `wozmon` |
| `programs/wozmon.asm` | The Woz Monitor (Apple 1), adapted to the UART registers: examine, deposit and run memory from a serial terminal |

### Disk label test

`programs/disk_label.asm` reads the start of the [flash disk](disk-and-menu.md) and prints it, to prove the flash reader
and its pins on the real board. Write a disk first, and save what is in the flash chip before that:

```sh
build/backup_flash.sh ~/flash_backup.bin
build/upload_disk.sh
build/build.sh programs/disk_label.asm
build/upload.sh
build/monitor.sh
```

Then press the board's reset button. It should print:

```
COOP128 disk label test
01 00 44 46 43 36 34 20 44 49 53 4B 20 31 20 20
20 20 FF FF FF FF FF FF FF FF FF FF FF FF FF FF
PASS: this is a COOP128 disk
```

If every byte is `FF` or `00`, either no disk has been written or the flash pins are wrong. If the bytes look shifted, such
as `02 00 88`, the timing is wrong by one bit. `test/run_disk.sh` runs the same program in simulation.

### Self-test

`test/selftest/selftest.asm` runs all 153 instruction tests from the main `test/asm_tests/` folder on the board and checks the
RAM each one leaves behind. The IRQ and NMI tests aren't included, because they need the pins driven.
A run takes about 12 seconds. Build it with
`build/build.sh test/selftest/selftest.asm`, upload it, then start `build/monitor.sh` and press the board's reset
button to see a run from the beginning:

```
S6502C self-test
1/153 adc_abs ok
2/153 adc_abs_x ok
...
153/153 tya ok
stray writes ok
CPU clocks in the tests: 46918
RESULT: PASS, all 153 tests passed
```

* **A failed test** prints `FAIL` and up to four wrong bytes, such as `$0300 want 5A got 00`. The test's
  `.asm` says what is stored at each address.
* **A hang** leaves the name of the test that caused it as the last thing printed. The runner uses the CPU
  that it's testing, so a fault in a basic instruction can also stop it or garble its output.
* **`stray writes`** checks at the end that no test wrote to a part of RAM below `$4000` that it shouldn't use.
* **`CPU clocks in the tests`** is the total from the performance counter. It runs only while a test does, so
  printing and checking aren't included. It adds a fixed 37 clocks for each test. The count doesn't depend on the
  clock speed, and is the same on every run, so a change means that the CPU or the tests changed.
* **`the RAM from $4000 does not hold the test programs`** means that the programs weren't unpacked correctly, and
  no tests were run.

The file is generated. After changing anything in the main `test/asm_tests/` or in
`test/selftest/runner.asm`, run:

```sh
python3 test/selftest/gen_selftest.py  # rebuild test/selftest/selftest.asm
python3 -m pytest test/selftest        # check it on the reference model, with injected faults
test/run_selftest.sh                   # run it on the real Verilog and decode the UART
```

The programs and their expected results don't fit in the 16 KB ROM together, so `gen_selftest.py` packs the
programs. The runner unpacks them into RAM from `$4000` and runs them there. The script also moves the few
accesses above `$3FFF` down, out of the way of the programs. About 200 bytes of the ROM are free. The expected results come from the reference model and are checked
against each test's `.json`.

### UART test

`test/run_uart.sh` runs `programs/echo.asm` on the real Verilog in Verilator and checks that every character
comes back once, unchanged, with nothing extra. It covers power-up, back-to-back characters, a sender 3% fast
or slow, short glitches on the line, and characters with a bad stop bit. Run it after changing the UART or
`reg_uart.v`.

### Flash reader test

`test/run_flash.sh` tests the flash reader, `src/reg_flash.v`, on its own, with a model of the flash chip in
`test/flash/`. Run it after changing the module. See [flash disk and program menu](disk-and-menu.md).

### Menu test

`python3 -m pytest test/menu` checks the menu ROM on the reference model, with a flash disk and typed input: listing,
typing, loading, bad and damaged files, flash failures, ROM calls and interrupts. `test/run_disk.sh` loads and runs two
programs from the menu on the real Verilog. Run both after changing `programs/menu.asm`.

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
* **[Flash disk and program menu](disk-and-menu.md):** the disk format, and an interim menu for the test image.
* **[Registers](registers.md):** the register map, drawing commands and video memory layouts.
