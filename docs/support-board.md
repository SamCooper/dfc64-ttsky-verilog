# Support board

The support board is the planned PCB that carries the DFC64 chip and turns it into a working computer,
with a keyboard, a screen and a built-in flash disk. It is at the hardware design stage: this page records
the design intent, and nothing on it has been built. Timings are estimates, and the memory map can change
until the chip goes to fabrication.

The KiCad files in [`SupportBoard/`](../SupportBoard/) are an earlier design and don't match this page.

The chip only needs an address register, memory and an address decoder that follow its bus protocol (see
[External hardware](../README.md#external-hardware)). This board is one way to build them. A
[Tang Nano 9K FPGA board](../fpga/README.md#io-and-video-board) plugs in as the I/O and video card. It also
generates the CPU clock and reset, so the board has no oscillator of its own.

All logic is a fast 3.3 V family such as 74LVC. At 3.3 V, 74HC parts would limit the clock to about 4 MHz.

## Memory map

| Address range | Size | Device |
| :--- | :--- | :--- |
| `$0000`–`$8FFF` | 36 KB | RAM, including zero page and stack |
| `$9000`–`$97FF` | 2 KB | I/O registers, in the FPGA |
| `$9800`–`$9FFF` | 2 KB | Expansion cards, such as a sound card |
| `$A000`–`$BFFF` | 8 KB | Window into video memory, in the FPGA |
| `$C000`–`$FFFF` | 16 KB | ROM, including the vectors at `$FFFA`–`$FFFF` |

## Address register (4× 74LVC163)

The CPU sends each address over `uio[7:0]` in two halves. The board builds the external
address register from synchronous presettable counters rather than plain latches, because they can also
increment for `ADDR_INC` and clear for `ZP_CLR_n`.

| Counter pair | Holds | `D` inputs | `PE_n` (load) | `CEP` (count) | `SR_n` (clear) |
|:--|:--|:--|:--|:--|:--|
| Low (2 chips) | A7–A0 | `uio[7:0]` | `LOAD_L_n` | `ADDR_INC` | Tied high |
| High (2 chips) | A15–A8 | `uio[7:0]` | `LOAD_H_n` | `ADDR_INC` | `ZP_CLR_n` |

`CET` of the lowest chip is tied high and each chip's `TC` drives `CET` of the next chip up, so an
increment carries across all four chips and the address rolls over the full 16 bits. On the 163,
clear takes priority over load, and load over count, so asserting `ZP_CLR_n` with `ADDR_INC` clears the
high byte even when the low byte carries, as the CPU requires.

The FPGA watches the same bus and strobes, and keeps its own copy of the address.

## Address decoder (74LVC00)

One quad NAND gate decodes A15–A12. The RAM's two chip enables do part of the work.

| Gate | Inputs | Output |
|:--|:--|:--|
| 1 | A15, A14 | `ROM_CE_n`, which also drives the RAM's `CE2` (active high) |
| 2 | A15, A13 | X |
| 3 | A15, A12 | Y |
| 4 | X, Y | The RAM's `CE1` (active low) |

This selects the RAM for `$0000`–`$8FFF`, the ROM for `$C000`–`$FFFF`, and neither for `$9000`–`$BFFF`.
The FPGA decodes its own two ranges from its copy of the address. It drives the data bus only for reads of
those ranges, and never answers at `$9800`–`$9FFF`.

## Memory

| | RAM | ROM |
|:--|:--|:--|
| Part | CY62128EV30LL-45SXI | SST39LF010-55-4C-NHE flash, in a PLCC-32 socket |
| Size | 128K × 8, of which 36 KB is used | 128K × 8, as eight 16 KB images chosen by jumpers |
| Access time | 45 ns | 55 ns |
| Supply | 2.2–3.6 V | 3.0–3.6 V |
| Upper address pins | A16 to ground through a jumper | A14–A16 set by jumpers, not by the CPU |
| Chip enable | `CE1` and `CE2` from the decoder | `ROM_CE_n` |
| Output enable | `MEM_OE_n` | `MEM_OE_n` |
| Write enable | `RAM_WE_n` (below) | Tied high |

* **RAM footprint:** the SOIC-32 package is 450 mil (body about 11.4 mm wide), wider than the common 7.5 mm
  SOIC-32 footprint.
* **RAM jumper:** the A16 jumper lets the other half of the chip be reached later.
* **ROM programming:** done out of the board, in a programmer with a PLCC-32 adapter. Each image starts at
  `$C000` and has the vectors in its last 6 bytes.
* **ROM part:** the LF version is the fast one. The SST39VF010 is slower (70 ns), and the SST39SF010A is a 5 V part:
  don't buy that one. The `4C` in the part number is the commercial temperature grade.

### RAM write enable

`RAM_WE_n` is `MEM_WE_n` OR `CLK`, from one 74LVC1G32 gate. `MEM_WE_n` comes from combinational logic in
the CPU, so it can glitch just after the rising edge of `CLK`, while the address and chip selects are still
settling. The gate allows a write only in the second half of the clock, while `CLK` is low.

* The RAM needs a write pulse of at least 35 ns. At 8.44 MHz with an even clock it gets 59 ns.
* The CPU's write data must be valid at least 25 ns before `CLK` rises.
* The practical limit is about 11 MHz, allowing 10 ns of margin.
* `MEM_OE_n` stays high in write cycles: no microcode step reads and writes together.
* The FPGA doesn't need the gated signal. It captures writes on the rising edge of `CLK`.
* `CLK` for this gate comes from the trace that feeds the CPU, close to it.
* If the clock is stopped, it must stop high.

### Data bus series resistors

Most reads are followed at once by a clock in which the CPU drives the bus, usually to send the next
address. The memory takes time to let go after `MEM_OE_n` rises (up to 18 ns for the RAM), so for a moment
both can drive the bus.

A resistor of 47–100 Ω in series with each data pin of the RAM, the ROM and the FPGA limits the current
during that overlap. They go at the device's end of the trace. The larger values slow reads slightly, so the
final value depends on the read timing below. Expansion cards should fit their own.

### Read timing

The fastest [CPU clock](../fpga/io-video-board.md#clocks) is 8.44 MHz, which gives a read one clock of 118.5 ns.
With the 55 ns ROM, that is spent roughly as follows:

| Step | Time |
|:--|:--|
| Address counters change and the chip select settles | 20 ns |
| ROM access | 55 ns |
| Chip's pads, and the path through the CPU's ALU to its registers | 25 ns |
| Margin | 18 ns |

The chip's own delay is the least certain figure, so check the top speed on the real board. The next speed down,
4.22 MHz, gives a clock of 237 ns.

* **70 ns ROM:** the SST39VF010 would leave only about 3 ns at the top speed. It is fine at 4.22 MHz.
* **74HC logic:** at 3.3 V the first step would take about 90 ns, which is too slow for the top speed.

## Clock, reset and design selection

The FPGA provides all three:

* **Clock:** four speeds from 1.05 to 8.44 MHz, starting at the slowest, plus single-step.
* **Reset:** a resistor of about 10 kΩ to ground holds the CPU in reset while the FPGA configures. One of the
  Tang Nano's buttons is the reset button. Check that nothing on the Tang Nano pulls the reset pin high.
* **Design selection:** the FPGA steps the Tiny Tapeout chip to the DFC64 design at power-up, through a one-way
  1.8 V to 3.3 V level shifter such as a TXU0304.

The selection sequence is:

1. Hold the CPU in reset with `ctrl_ena` low.
2. Pulse `ctrl_sel_rst_n` low once.
3. Pulse `ctrl_sel_inc` once per step, up to the design number. It counts rising edges.
4. Raise `ctrl_ena`, start the clock, then release reset after some clock cycles.

About 1 µs high and 1 µs low is a cautious choice for the pulses, as no official timing was found. Keep
`ctrl_sel_inc` short and clean, with about 33 Ω in series and a pull-down. The design number is a constant in
the FPGA, set once it is known.

Jumpers allow an external clock, reset and design selection, to test the board without the FPGA.

The chip's outputs are disconnected until its design is selected, so the active-low strobes (`LOAD_L_n`,
`LOAD_H_n`, `ZP_CLR_n`, `MEM_WE_n`, `MEM_OE_n`) need pull-ups and `ADDR_INC` needs a pull-down. `NMI_n` needs a pull-up if it isn't used.

## Expansion header

The header carries D0–D7, A0–A15, `CLK`, reset, `MEM_OE_n`, `RAM_WE_n`, `IRQ_n`, 3.3 V, 5 V and several
grounds. All signals are 3.3 V.

* A card decodes `$9800`–`$9FFF` itself and drives the data bus only for reads there.
* `IRQ_n` is shared, with one pull-up on the board. Every device, including the FPGA, only pulls it low or
  lets go. Software checks each device to find the source.

## Keyboard and screen

The keyboard is PS/2, connected to the FPGA through a level shifter for 1.8 V to 5 V open-drain signals, such as
a TXS0102.

### Panel

The panel is a BuyDisplay [ER-TFT043A1-7](https://www.buydisplay.com/download/manual/ER-TFT043A1-7_Datasheet.pdf),
ordered on 27 December 2026.

| | |
|:--|:--|
| Type | 4.3-inch IPS, 800×480, ST7262 driver, 350 cd/m² typical |
| Size | Module 105.42 × 67.07 × 2.9 mm, picture 95.04 × 53.86 mm |
| Supply | 2.8–3.3 V, 3.0 V typical, 4.0 V absolute maximum |
| Backlight | Two strings of 5 LEDs: 15.5 V typical and 16.5 V maximum at 35 mA, 40 mA maximum |

It plugs into a 40-pin, 0.5 mm FPC connector on this board. The pin order matches the Tang Nano's own panel
connector:

| Pins | Signal | Pins | Signal |
|:--|:--|:--|:--|
| 1 | LEDK | 31 | DISP |
| 2 | LEDA | 32 | HSYNC |
| 3 | GND | 33 | VSYNC |
| 4 | VCC | 34 | DE |
| 5–12 | R0–R7 | 35 | Not connected |
| 13–20 | G0–G7 | 36 | GND |
| 21–28 | B0–B7 | 37–40 | Touch, or not connected |
| 29 | GND | | |
| 30 | CLK | | |

* **Signals:** the 20 panel signals come from the Tang Nano's headers, on the
  [pins listed for the FPGA](../fpga/io-video-board.md#pins).
* **Colour bits:** the FPGA drives the top 5, 6 and 5 bits of red, green and blue. Join each unused low bit to a
  top bit of the same colour (R0–R2 to R5–R7, G0–G1 to G6–G7, B0–B2 to B5–B7), so that full white is reached.
* **DISP:** pull up to 3.3 V. Leave the touch pins unconnected.
* **Signal quality:** the Tang Nano's headers have only one ground pin. Keep the traces short over a solid ground
  plane, fit about 33 Ω in series on each signal, and use the lowest FPGA drive strength that works.
* **One panel at a time:** the Tang Nano's own connector can be used for the first test pattern, but never fit
  panels to both.

### Backlight

These are starting values, to be checked against the panel and driver datasheets.

* A boost LED driver such as a TPS61169, from 5 V, with open-circuit protection.
* A 6.2 Ω sense resistor, with 10 kΩ from it to the feedback pin.
* 180 kΩ from the feedback pin to the wiper of a 10 kΩ knob, connected between 3.3 V and ground.

With a 0.204 V feedback voltage this gives about 5 to 35 mA. A higher wiper voltage is dimmer, and if the wiper
loses contact the current stays inside that range. Test with a dummy load before fitting the panel. FPGA pin 86
must stay low so that the Tang Nano's own backlight driver stays off. That it does this is assumed from the pin's
name (`RGB_BL`).

Fit a jumper that disables the backlight driver. With no panel connected, its output could rise to its protection
limit, possibly over 30 V, on the empty connector.

### Keeping HDMI possible

The panel is the planned display. These points only keep the Tang Nano's HDMI port usable later, with the panel
unplugged and the backlight jumper set to off. HDMI shares FPGA pins 68–75 with the panel, and nothing else uses them.

* **Resistors at the header:** put the 33 Ω series resistors for pins 68–75 right at the Tang Nano's header pins, with
  no more than a few millimetres of trace before them. Use separate resistors for these 8, not 4-way arrays, so that
  they can be removed if the traces spoil the HDMI signal.
* **Colour links on the panel side:** join the panel's unused low colour bits to the top bits after the resistors, not
  before.
* **Board edge:** put the HDMI end of the Tang Nano at the edge of the board, with room for the plug.

**Never use HDMI with the panel plugged in.**

## Markings

The silkscreen for the I/O and video card, in capitals and with these line breaks:

```
420405
DISPLAY AND VECTOR ENGINE II
(C) 1942 DFC
```

If space is tight:

```
420405
DISPLAY AND VECTOR
ENGINE II
(C) 1942 DFC
```

The year is deliberate. Always print the name in full, never shortened or with one word per line.

## Checks

* **Panel contacts:** find which side of the FPC they are on. They are expected on the display side, but the
  datasheet text doesn't say.
* **Top CPU speed:** once the board runs, check that reads are reliable at 8.44 MHz.
* **Panel supply:** check that the 3.3 V supply doesn't run high, as 3.3 V is the top of the panel's normal range.
* **Pixel clock:** check that 33.75 MHz suits the panel (ST7262 datasheet). The panel's datasheet text gave no
  signal timings.
* **Flash pins:** trace FPGA pins 59–62 to the flash chip on the
  [Tang Nano schematic](https://dl.sipeed.com/fileList/TANG/Nano%209K/2_Schematic/Tang_nano_9K_3674_schematics.pdf).
* **Panel connector:** before power-up, check that the pin 1 marks are at the same end, and the continuity of the
  grounds.
* **First chip test:** design 0 on Tiny Tapeout's GF0p2 chip is a ROM that identifies the chip. If this run has one,
  read it with a Pico before trying the CPU.

## Still to decide

* **Breakout board:** the plan is to use Tiny Tapeout's, but the connection waits for the version for this run. For
  reference only, the SkyWater breakout v3.2 used two Hirose DF12NB 0.5 mm sockets underneath, needed only 3.3 V,
  and had 1 kΩ pull-downs on `ctrl_ena` and `ctrl_sel_rst_n`.
* **Data bus resistor value.**

## References

* [Tiny Tapeout design selection guide](https://tinytapeout.com/guides/get-started-had-gf0p2/#multiplexer-crash-course),
  with a signal diagram. It is for the GF0p2 chip, so don't copy its power advice.
* [Tiny Tapeout PCB files](https://github.com/TinyTapeout/pcb-files)
* [Tiny Tapeout GPIO specifications](https://tinytapeout.com/specs/gpio/)
