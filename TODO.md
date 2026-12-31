# To do

What is left to do on the S6502C and the COOP128, in the order we plan to do it. Tick items off as they are finished, and
move them if the plan changes. The details are in the linked pages.

Loading programs from flash works, on the Tang Nano alone. Next comes the support board, tested with the [CPU running in
the FPGA](docs/support-board.md#testing-without-the-chip) in place of the chip. The chip is submitted only after that, so
anything the board shows up can still be fixed in its Verilog. No Tiny Tapeout shuttle has been chosen yet.

## 1. Load programs from flash

This only needs the Tang Nano. The disk format, memory rules and ROM calls are on the
[flash disk and menu page](fpga/disk-and-menu.md).

- [x] Agree the memory rules for programs, and write up the disk format and ROM calls.
- [x] Write the tests for the flash reader, with a model of the flash chip.
- [x] Write the flash reader, `fpga/src/reg_flash.v`, until `fpga/test/run_flash.sh` passes.
- [x] Connect it in the harness, and add the flash pins (59–62) to the constraints.
- [x] Write the disk builder and the upload script.
- [x] Prove that a PC can write a disk to the flash chip, with `fpga/build/upload_disk.sh`.
- [x] Read the disk label on the real board, with the [disk label test](fpga/README.md#disk-label-test). This proves the
      pins and the flash reader.
- [x] Write the menu ROM and the ROM calls, `fpga/programs/menu.asm`, tested in simulation first.
- [x] Convert `echo` to run from the disk: `fpga/programs/disk/echo.asm`.
- [x] Convert `hello` and `wozmon` the same way.
- [x] Load and run each of them on the real board.
- [ ] Build and upload the image and the disk again, together, now that they are renamed. The new menu doesn't accept the
      old disk label.

## 2. Settle what the schematic needs

- [x] Run the [self-test](fpga/README.md#self-test) on the Tang Nano with the shorter `BRK` and `JSR`. Expect
      `CPU clocks in the tests: 46918`.
- [x] Look up how quickly the ROM lets go of the bus after a read, then choose the
      [data bus resistor](docs/support-board.md#data-bus-series-resistors) value.
- [ ] Design the power supply: where the 5 V comes from, whether the board needs its own 3.3 V regulator, and how much
      current everything needs.
- [x] Choose the [pull-up and pull-down](docs/support-board.md#pull-ups-and-pull-downs) values.
- [ ] Decide the [expansion header](docs/support-board.md#expansion-header): the connector, its pin order, and how many
      slots.
- [ ] When the panel arrives, work through its [checks](docs/support-board.md#checks), starting with which side the
      contacts are on.
- [ ] Show a test pattern on the panel, using the Tang Nano's own connector. This proves the panel, its pixel clock and
      the FPGA pins before the board is made.
- [x] Settle which [breakout board](docs/support-board.md#chip-connection) the chip comes on.

## 3. Build the support board

- [ ] Draw the new schematic in KiCad. The files in `SupportBoard/` are an earlier design.
- [ ] Review the schematic against the [support board page](docs/support-board.md): decoder, bank register, write gate,
      power supply, series resistors, pull-ups and pull-downs, level shifters, and connector pin order and positions.
- [ ] Order the [parts](#parts-to-buy), starting with the ones that take longest to arrive.
- [ ] Lay out the PCB, review it, and order it.
- [ ] Assemble the board. Test the power supplies first, then the backlight with a dummy load, before fitting the panel.

## 4. Test the board with the CPU in the FPGA

- [ ] Make an FPGA image with the CPU, clock, reset and serial port, using the board's address counters, RAM and ROM
      instead of its own. Test it in simulation first.
- [ ] Add the `BANK` register to the FPGA, and test all seven [RAM banks](docs/support-board.md#banked-ram). ROM programs
      that use `$4000`–`$7FFF`, such as the self-test, must first select bank 1.
- [ ] Run a simple ROM that sends text over the serial port, at the slowest clock.
- [ ] Check the [write data timing](docs/support-board.md#ram-write-enable) with a scope on `RAM_WE_n` and a data line, at
      the RAM's pins. The data must not change until `RAM_WE_n` has risen.
- [ ] Look for ringing on `CLK` and `RAM_WE_n` with the scope, and change their 33 Ω resistors if needed.
- [ ] Run the self-test and compare its clock count with the test image's.
- [ ] Raise the clock a step at a time, up to 8.44 MHz. The real chip will be slower to respond than the FPGA, so passing
      here doesn't prove the top speed for the chip.

## 5. Build the video card and its software

Each step is tested on the board before the next, with the FPGA's logic and block RAM use checked each time. See the
[design](fpga/io-video-board.md).

- [ ] Settle the open points in the [registers](fpga/registers.md#to-decide).
- [ ] Text modes and keyboard.
- [ ] Choose the operating system and BASIC, and design the command prompt.
- [ ] USB serial loader in ROM, then writing to the flash disk, and DOS.
- [ ] Bitmap modes and page swap.
- [ ] Multiplier and divider.
- [ ] Drawing engine: clear, copy and lines, then filled triangles.
- [ ] Tiles, then sprites. These may have to wait until the CPU is out of the FPGA.
- [ ] Later-stage drawing commands, if there is room.
- [ ] Write the 3D demo.

## 6. Finish and submit the chip

This only needs stage 4 to be done, so it can run alongside stage 5 if a shuttle comes up.

- [ ] Choose a shuttle and note its deadline. Check that its chips use the
      [breakout the board is made for](docs/support-board.md#chip-connection), and 3.3 V I/O.
- [ ] Freeze the Verilog, with any fixes from testing the board.
- [ ] Harden the frozen design. The last local run (11 November) is older than the current Verilog. It had no DRC, LVS or
      antenna errors, but missed setup timing by 1.9 ns on the data outputs at the slow corner, with a 20 ns clock.
      Generate the hardening configuration again first, as the local copy has the old file names.
- [ ] Settle the tile size. It is temporarily 1×2, which was about 46% full in that run.
- [ ] Set the clock period for hardening, and `clock_hz` in `info.yaml` (now 0). The board needs 8.44 MHz at most.
- [ ] Use the new timing report to replace the 25 ns estimate for the chip in the
      [read timing](docs/support-board.md#read-timing).
- [ ] Run the full test suite on the [gate-level netlist](docs/testing.md#gate-level-simulation).
- [ ] Check that all the GitHub Actions pass, and read through the [datasheet](docs/info.md).
- [ ] Submit.

## 7. Bring up the real chip

- [ ] Connect the chip to the board, and add the design selection sequence to the FPGA.
- [ ] Take the CPU out of the FPGA image, and repeat the tests from stage 4 on the chip. Include the
      write data timing, as the chip's delays differ from the FPGA's.
- [ ] Bring up the video card, keyboard and disk with the chip.

## Parts to buy

For one support board. Buy spares of anything small. Tick a part off when it is ordered.

**Order first:**

- [ ] ROM: SST39LF010-55-4C-NHE. It is listed at 6 weeks. Not the SST39SF010A, which is a 5 V part.
- [ ] 60-pin breakout connector: DF12NB(5.0)-60DP-0.5V(51), LCSC C2847989. Check the stock.
- [ ] 50-pin breakout connector: DF12NB(5.0)-50DP-0.5V(51), LCSC C3020266. Check the stock.

**Chips:**

- [ ] RAM: CY62128EV30LL-45SXI, in the wide SOIC-32 package.
- [ ] 5 × 74LVC163: four for the address, one for the RAM bank.
- [ ] 1 × 74LVC00, the address decoder.
- [ ] 1 × 74LVC1G32, the RAM write gate.
- [ ] 1 × one-way level shifter with 4 channels, 1.8 V to 3.3 V, such as a TXU0304.
- [ ] 1 × keyboard level shifter, such as a TXS0102.
- [ ] 1 × backlight driver, such as a TPS61169, with the inductor, diode and capacitors from its datasheet.

**Resistors and capacitors:**

- [ ] 24 × 100 Ω, for the [data bus](docs/support-board.md#data-bus-series-resistors): 8 each for the RAM, ROM and FPGA.
- [ ] 24 × 33 Ω: 20 for the panel, and one each for `CLK`, the external clock, `RAM_WE_n` and `ctrl_sel_inc`. At least the
      8 for FPGA pins 68–75 must be separate resistors, not arrays.
- [ ] Plenty of 0 Ω, in the same package size, to replace any 33 Ω that turn out not to be needed. Keep the 100 Ω ones on the
      data bus: they limit the current when two chips drive it at once.
- [ ] [Pull-ups and pull-downs](docs/support-board.md#pull-ups-and-pull-downs): 11 × 10 kΩ, and 1 × 3.3 kΩ for `IRQ_n`.
- [ ] Backlight: 6.2 Ω, 10 kΩ and 180 kΩ, and a 10 kΩ knob.
- [ ] Decoupling capacitors: normally 100 nF for each chip, plus some larger ones for the supplies.

**Connectors and sockets:**

- [ ] PLCC-32 socket for the ROM.
- [ ] 40-pin, 0.5 mm FPC connector for the panel. First find which side the panel's contacts are on.
- [ ] Sockets for the Tang Nano's two rows of pins.
- [ ] PS/2 socket for the keyboard.
- [ ] Header for the expansion cards, and pin headers and jumpers.
- [ ] Power: a 5 V input connector and a 3.3 V regulator, if the board needs its own. The supply isn't designed yet.

**Tools:**

- [ ] A programmer that supports the SST39LF010, with a PLCC-32 adapter, if you don't have one.

**Already have or ordered:**

- [x] Tang Nano 9K.
- [x] Panel: ER-TFT043A1-7, ordered on 27 December 2026.

## Decided

- The chip comes on Tiny Tapeout's [Sky130 breakout v3.2](docs/support-board.md#chip-connection), with 50-pin and 60-pin
  0.5 mm connectors. The support board supplies it with 3.3 V only.
- The [bus overlap](docs/support-board.md#data-bus-series-resistors) and the
  [`MEM_WE_n` glitch](docs/support-board.md#ram-write-enable) are handled on the board. The chip isn't changed for them.
- The data bus series resistors are 100 Ω.
