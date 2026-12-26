# Support board

The support board is the planned PCB that carries the DFC64 chip and turns it into a working computer.
It doesn't exist yet: this page records the design intent. The KiCad files will be added to this
repository when they're ready.

The chip only needs an address register, memory and an address decoder that follow its bus protocol (see
[External hardware](../README.md#external-hardware)). This board is one way to build them, from standard
74HC parts.

All parts share one free-running oscillator with the chip, so every part changes state on the same
rising edge.

## Address register (4× 74HC163)

The CPU sends each address over `uio[7:0]` in two halves. The board builds the external
address register from synchronous presettable counters rather than plain latches, because they can also
increment for `ADDR_INC` and clear for `ZP_CLR_n`.

| Counter pair | Holds | `D` inputs | `PE_n` (load) | `CEP` (count) | `SR_n` (clear) |
|:--|:--|:--|:--|:--|:--|
| Low (2 chips) | A7–A0 | `uio[7:0]` | `LOAD_L_n` | `ADDR_INC` | Tied high |
| High (2 chips) | A15–A8 | `uio[7:0]` | `LOAD_H_n` | `ADDR_INC` | `ZP_CLR_n` |

`CET` of the lowest chip is tied high and each chip's `TC` drives `CET` of the next chip up, so an
increment carries across all four chips and the address rolls over the full 16 bits. On the 74HC163,
clear takes priority over load, and load over count, so asserting `ZP_CLR_n` with `ADDR_INC` clears the
high byte even when the low byte carries, as the CPU requires.

## Address decoder (74HC138 and 74HC08)

A 74HC138 decodes A15–A13 into eight active-low 8 KB block selects, `Y0`–`Y7`. AND gates (74HC08)
merge adjacent selects into larger chip selects: an AND of active-low signals is low when either input
is low.

| Address range | Size | Selects | Device |
| :--- | :--- | :--- | :--- |
| `$0000`–`$5FFF` | 24 KB | `Y0`·`Y1`·`Y2` | System RAM, including zero page and stack |
| `$6000`–`$7FFF` | 8 KB | `Y3` | Memory-mapped I/O, provided by the FPGA board (PS/2 keyboard; can be decoded further) |
| `$8000`–`$BFFF` | 16 KB | `Y4`·`Y5` | Video RAM, provided by the FPGA board (framebuffer for the LCD) |
| `$C000`–`$FFFF` | 16 KB | `Y6`·`Y7` | Boot ROM, including the vectors at `$FFFA`–`$FFFF` |

## Memory

* **Address pins:** driven continuously by the counters.
* **Data pins:** on the shared `uio[7:0]` bus.
* **`OE_n` / `WE_n`:** driven directly by `MEM_OE_n` / `MEM_WE_n`.
* **`CS_n`:** from the decoder.

The memory must put read data on the bus within one clock of the address being stable, so its access
time sets the board's maximum clock rate. All parts must run at the Tiny Tapeout I/O voltage.

## I/O and video

The [Tang Nano 9K FPGA board](../fpga/README.md) plugs into the bus as the I/O and video device. It
answers in the I/O block with a PS/2 keyboard interface, and in the video RAM block with a framebuffer
that it scans out to a 5-inch colour LCD through its onboard RGB interface.

## Still to decide

* The I/O register layout in the `$6000` block, and any other I/O devices besides the keyboard.
* The video mode and framebuffer format for the LCD.
* Clock frequency, which depends on the memory parts chosen and the Tiny Tapeout I/O timing.
