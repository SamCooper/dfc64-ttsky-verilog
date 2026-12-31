# COOP128 support board

![COOP128 logo](coop128-logo.svg "COOP128")

The COOP128 is a computer built around the S6502C chip, with a keyboard, a screen and a built-in flash disk. The
support board is its planned main PCB, which carries the chip. It is at the hardware design stage: this page records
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
| `$0000`–`$3FFF` | 16 KB | Fixed RAM: zero page, stack and system data |
| `$4000`–`$7FFF` | 16 KB | [Banked RAM](#banked-ram): one of seven banks, 112 KB in total |
| `$8000`–`$97FF` | 6 KB | Expansion cards, such as a sound card |
| `$9800`–`$9FFF` | 2 KB | I/O registers, in the FPGA |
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

One quad NAND gate does all the decoding on the board, including the [RAM bank](#banked-ram):

| Gate | Inputs | Output |
|:--|:--|:--|
| 1 | A15, A14 | `ROM_CE_n` |
| 2 | Bank bit 0, A14 | The RAM's A14 pin |
| 3 | Bank bit 1, A14 | The RAM's A15 pin |
| 4 | Bank bit 2, A14 | The RAM's A16 pin |

The RAM's `CE1` (active low) comes straight from the CPU's A15, and its `CE2` is tied to 3.3 V. This selects the RAM for
`$0000`–`$7FFF`, the ROM for `$C000`–`$FFFF`, and neither for `$8000`–`$BFFF`.

The FPGA decodes `$9800`–`$BFFF`, one unbroken range, from its copy of the address. It drives the data bus only for reads
there, and never answers at `$8000`–`$97FF`.

## Memory

| | RAM | ROM |
|:--|:--|:--|
| Part | CY62128EV30LL-45SXI | SST39LF010-55-4C-NHE flash, in a PLCC-32 socket |
| Size | 128K × 8, all used, through [banks](#banked-ram) | 128K × 8, as eight 16 KB images chosen by jumpers |
| Access time | 45 ns | 55 ns |
| Supply | 2.2–3.6 V | 3.0–3.6 V |
| Upper address pins | A14–A16 from the decoder | A14–A16 set by jumpers, not by the CPU |
| Chip enable | `CE1` from A15, `CE2` to 3.3 V | `ROM_CE_n` |
| Output enable | `MEM_OE_n` | `MEM_OE_n` |
| Write enable | `RAM_WE_n` (below) | Tied high |

* **RAM footprint:** the SOIC-32 package is 450 mil (body about 11.4 mm wide), wider than the common 7.5 mm
  SOIC-32 footprint.
* **ROM programming:** done out of the board, in a programmer with a PLCC-32 adapter. Each image starts at
  `$C000` and has the vectors in its last 6 bytes.
* **ROM part:** the LF version is the fast one. The SST39VF010 is slower (70 ns), and the SST39SF010A is a 5 V part:
  don't buy that one. The `4C` in the part number is the commercial temperature grade.

### Banked RAM

The CPU sees 32 KB of RAM at a time, but can reach all 128 KB of the chip. The lower 16 KB is fixed. The upper 16 KB, at
`$4000`–`$7FFF`, shows one of seven banks, chosen by the `BANK` register at `$980A`. The
[register reference](../fpga/registers.md#system-9800) covers how software uses it.

The register is a fifth 74LVC163, which loads but never counts:

| 74LVC163 pin | Connect to |
|:--|:--|
| `D0`–`D2` | Data bus D0–D2 |
| `D3` | Ground. `Q3` is unconnected: a spare fourth bit |
| `PE_n` (load) | `LOAD_BANK_n`, from the FPGA |
| `CP` (clock) | `CLK`, the same one as the CPU |
| `SR_n` (clear) | CPU reset |
| `CEP`, `CET` (count) | Ground |
| `Q0`–`Q2` | Bank bits 0–2, to the decoder |

* **`LOAD_BANK_n`** is low while the CPU writes to `$980A`. The FPGA works it out from its copy of the address and
  `MEM_WE_n` without waiting for a clock edge, because it has to reach the 163 before the `CLK` edge that ends the write.
  It goes through the fourth channel of the design selection's level shifter.
* **Pull-up:** `LOAD_BANK_n` has a [10 kΩ one](#pull-ups-and-pull-downs) on the 163's side, so that nothing loads while
  the FPGA starts.
* **Reset:** the 163 clears on a `CLK` edge, so the clock must run while the CPU is held in reset, as it does in the
  [start-up sequence](#clock-reset-and-design-selection).
* **The fixed RAM is the top 16 KB of the chip.** When A14 is 0, the three gates all give 1, whatever the bank. When A14
  is 1, they give the bank number inverted, so the banks are in reverse order inside the chip. Software can't see either.
* **Bank 0** gives the same address in the chip as the fixed RAM, so it shows that a second time.
* **The RAM's other address pins**, A0–A13, connect to the CPU's as normal. The CPU's A14 does **not** go to the RAM's A14.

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
* Fit **33 Ω** in series at the gate's output, to stop ringing from causing a false write. It delays the end of the write
  by about 1 ns. That is safe for the address: no microcode step writes and changes the address in the same clock, so
  the address stays put for another whole clock. The RAM needs no data hold time, but the data must not change before
  `RAM_WE_n` rises, so check that on the real board.

### Data bus series resistors

Most reads are followed at once by a clock in which the CPU drives the bus, usually to send the next
address. The memory takes time to let go after `MEM_OE_n` rises: up to 15 ns for the 55 ns ROM, and up to 18 ns for
the RAM. For that moment both can drive the bus.

Fit **100 Ω** in series with each data pin of the RAM, the ROM and the FPGA, at the device's end of the trace. Expansion
cards should fit their own.

| Resistor | Most current per pin in the overlap | Delay added to a read | Margin left at 8.44 MHz |
|:--|:--|:--|:--|
| 47 Ω | 70 mA | 2 ns | 16 ns |
| 68 Ω | 49 mA | 3 ns | 15 ns |
| 100 Ω | 33 mA | 5 ns | 13 ns |

The current is the worst case, 3.3 V across the resistor alone. The drivers' own resistance makes it lower. The delay
assumes 70 pF on each data line, which is an estimate. The margin is from the [read timing](#read-timing) below.

The figures from the datasheets are:

| | RAM | ROM |
|:--|:--|:--|
| Longest time to let go after `MEM_OE_n` rises | 18 ns | 15 ns (25 ns for the SST39VF010) |
| Output current, absolute maximum | 20 mA | 50 mA, one output for up to a second |
| Data pin capacitance, maximum | 10 pF | 12 pF |
| Load used to measure the access time | 30 pF | 30 pF |

* **RAM current:** the worst case of 33 mA is above the RAM's 20 mA. Staying under 20 mA takes 165 Ω in total, so the two
  drivers must add about 65 Ω. They probably do, but no datasheet promises it. The overlap lasts at most 18 ns.
* **If you want to be sure of 20 mA:** 180 Ω needs no help from the drivers. It adds about 9 ns to a read, which leaves
  about 9 ns at 8.44 MHz.
* **Bus load:** the bus is heavier than the 30 pF used for the access times, so a real read may be slightly slower than the
  table shows.

Sources: SST39LF010 datasheet
[DS20005023E](https://ww1.microchip.com/downloads/aemDocuments/documents/MPD/ProductDocuments/DataSheets/SST39LF010-SST39LF020-SST39LF040-SST39VF010-SST39VF020-SST39VF040-Data-Sheet-DS20005023.pdf),
and CY62128EV30 datasheet 38-05579 revision N.

### Read timing

The fastest [CPU clock](../fpga/io-video-board.md#clocks) is 8.44 MHz, which gives a read one clock of 118.5 ns.
With the 55 ns ROM, that is spent roughly as follows:

| Step | Time |
|:--|:--|
| Address counters change and the chip select settles | 20 ns |
| ROM access | 55 ns |
| Chip's pads, and the path through the CPU's ALU to its registers | 25 ns |
| Margin, before the data bus resistors | 18 ns |

The [data bus resistors](#data-bus-series-resistors) take about 5 ns of the margin, which leaves about 13 ns.

The chip's own delay is the least certain figure, so check the top speed on the real board. The next speed down,
4.22 MHz, gives a clock of 237 ns.

* **70 ns ROM:** the SST39VF010 would leave no margin at the top speed, once the resistors are counted. It is fine at
  4.22 MHz.
* **74HC logic:** at 3.3 V the first step would take about 90 ns, which is too slow for the top speed.

## Clock, reset and design selection

The FPGA provides all three:

* **Clock:** four speeds from 1.05 to 8.44 MHz, starting at the slowest, plus single-step.
* **Clock resistor:** fit **33 Ω** in series with `CLK`, right at the FPGA's pin. `CLK` feeds the CPU, the five 74LVC163s,
  the write gate and the expansion header, and ringing on it could count as an extra clock edge. Route it as one trace
  that passes each of them in turn, with short branches. An external clock joins at the jumper, after this resistor,
  so it needs its own.
* **Reset:** a resistor of about 10 kΩ to ground holds the CPU in reset while the FPGA configures. One of the
  Tang Nano's buttons is the reset button. Check that nothing on the Tang Nano pulls the reset pin high.
* **Design selection:** the FPGA steps the Tiny Tapeout chip to the S6502C design at power-up, through a one-way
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
`LOAD_H_n`, `ZP_CLR_n`, `MEM_WE_n`, `MEM_OE_n`) need pull-ups and `ADDR_INC` needs a pull-down.

### Pull-ups and pull-downs

| Signal | Resistor | Why |
|:--|:--|:--|
| `LOAD_L_n`, `LOAD_H_n`, `ZP_CLR_n`, `MEM_WE_n`, `MEM_OE_n` | 10 kΩ to 3.3 V, one each | Off until the design is selected |
| `ADDR_INC` | 10 kΩ to ground | Off until the design is selected |
| `LOAD_BANK_n`, on the 163's side | 10 kΩ to 3.3 V | No bank loads while the FPGA starts |
| `ctrl_sel_inc` | 10 kΩ to ground | No false steps while the FPGA starts |
| CPU reset | 10 kΩ to ground | Held in reset while the FPGA configures |
| `NMI_n` | 10 kΩ to 3.3 V | Not used by default |
| Panel `DISP` | 10 kΩ to 3.3 V | Panel always on |
| `IRQ_n` | 3.3 kΩ to 3.3 V | Shared: only the resistor brings it back high |

The 10 kΩ values aren't critical: about 4.7 kΩ to 47 kΩ works, because a chip drives the line both ways in normal use, or
the line never changes. `IRQ_n` is stronger because devices only pull it low, so a weak resistor would make it slow to rise.

## Chip connection

The chip comes soldered to a 50 × 50 mm Tiny Tapeout breakout board, which plugs into this one through a 60-pin and a
50-pin connector with 0.5 mm pitch. This was confirmed on 30 December 2026, and replaces the older breakout with 2.54 mm
pin headers. The current design with these connectors is the
[Sky130 breakout v3.2](https://github.com/TinyTapeout/breakout-pcb/tree/main/breakout-sky-qfn).

The part numbers and pins here are from the breakout's KiCad files, and were checked against the
[demo board v3.4](https://github.com/TinyTapeout/tt-demo-pcb). The two agree on every signal and power pin used here. Check
for a newer version before ordering the PCB.

### Connectors

They are Hirose DF12N, 0.5 mm pitch, surface mount. This board has the headers, the same two parts as the demo board:

| | On this board | LCSC part | Plugs into, on the breakout |
|:--|:--|:--|:--|
| 60-pin | DF12NB(5.0)-60DP-0.5V(51) | C2847989 | J1, DF12NB-60DS-0.5V(51) |
| 50-pin | DF12NB(5.0)-50DP-0.5V(51) | [C3020266](https://www.lcsc.com/datasheet/C3020266.pdf) | J3, DF12NB-50DS-0.5V(51) |

* **Height:** the (5.0) means that the boards sit 5 mm apart, so anything under the breakout must be lower than that.
* **Position:** the two connectors must be placed exactly relative to each other. Seen from above with pin 1 of both at the
  top, the 60-pin one is on the left. The centre of the 50-pin one is 38 mm to its right and 15 mm further down.
* **Footprint:** use `TT_HRS_CARRIER_REVC` from the demo board's KiCad project. It has both connectors in one footprint,
  already in the right places. It numbers the 60-pin connector's pads `L1`–`L60` and the 50-pin one's `R1`–`R50`.
* **Room:** the breakout reaches 6 mm to the left of the 60-pin connector's centre and 22 mm above it, and the same 6 mm to
  the right of the 50-pin connector's centre.
* **Assembly:** have the board maker fit these two, as 0.5 mm pitch is hard to solder by hand.

### Pins

These are the views from above, with pin 1 at the top left.

**60-pin connector, on the left:**

| Pin | Left column | Right column | Pin |
|--:|:--|--:|:--|
| 1 | **3.3 V** | GND | 2 |
| 3 | GND | GND | 4 |
| 5 | D0 | Analogue 0 | 6 |
| 7 | D1 | GND | 8 |
| 9 | D2 | Analogue 1 | 10 |
| 11 | GND | GND | 12 |
| 13 | D3 | Analogue 2 | 14 |
| 15 | D4 | GND | 16 |
| 17 | D5 | Analogue 3 | 18 |
| 19 | GND | GND | 20 |
| 21 | D6 | Analogue 4 | 22 |
| 23 | D7 | GND | 24 |
| 25 | Unconnected | Analogue 5 | 26 |
| 27 | GND | GND | 28 |
| 29 | Unconnected | GND | 30 |
| 31 | `IRQ_n` | GND | 32 |
| 33 | `NMI_n` | GND | 34 |
| 35 | GND | GND | 36 |
| 37 | `ui[2]`, unused | Analogue 11 | 38 |
| 39 | `ui[3]`, unused | GND | 40 |
| 41 | `ui[4]`, unused | Analogue 10 | 42 |
| 43 | GND | Reserved | 44 |
| 45 | `ui[5]`, unused | Analogue 9 | 46 |
| 47 | `ui[6]`, unused | GND | 48 |
| 49 | `ui[7]`, unused | Analogue 8 | 50 |
| 51 | GND | Reserved | 52 |
| 53 | Reset (`rst_n`) | Analogue 7 | 54 |
| 55 | GND | GND | 56 |
| 57 | `CLK` | Analogue 6 | 58 |
| 59 | GND | Reserved | 60 |

**50-pin connector, on the right:**

| Pin | Left column | Right column | Pin |
|--:|:--|--:|:--|
| 1 | GND | 5 V, not needed | 2 |
| 3 | `uo[7]`, unused | 5 V, not needed | 4 |
| 5 | `uo[6]`, unused | GND | 6 |
| 7 | `ZP_CLR_n` | **3.3 V** | 8 |
| 9 | `MEM_OE_n` | **3.3 V** | 10 |
| 11 | GND | GND | 12 |
| 13 | `MEM_WE_n` | Unconnected | 14 |
| 15 | `ADDR_INC` | Reserved | 16 |
| 17 | `LOAD_H_n` | Reserved | 18 |
| 19 | `LOAD_L_n` | GND | 20 |
| 21 | GND | Reserved | 22 |
| 23 | Unconnected | Unconnected | 24 |
| 25 | Unconnected | Reserved | 26 |
| 27 | Unconnected | GND | 28 |
| 29 | Reserved | Reserved | 30 |
| 31 | Reserved | Unconnected | 32 |
| 33 | GND | Unconnected | 34 |
| 35 | Reserved | Reserved | 36 |
| 37 | Reserved | GND | 38 |
| 39 | Reserved | Reserved | 40 |
| 41 | GND | Reserved | 42 |
| 43 | `ctrl_sel_rst_n` | GND | 44 |
| 45 | GND | `ctrl_ena` | 46 |
| 47 | `ctrl_sel_inc` | GND | 48 |
| 49 | Unconnected | Unconnected | 50 |

* **Power:** this board supplies only 3.3 V. The breakout makes the 1.8 V for the chip's core from it, with its own
  AP2112K-1.8 regulator. The 5 V pins lead only to resistors that aren't fitted on the breakout, so they can be left
  unconnected.
* **Design selection:** the breakout has 1 kΩ pull-downs on `ctrl_ena` and `ctrl_sel_rst_n`, so whatever drives them must
  supply about 3.3 mA each. `ctrl_sel_inc` has none, so its pull-down goes on this board.
* **Unused pins:** connect the grounds, except the eight below, tie `ui[2]`–`ui[7]` to ground, and leave `uo[6]`,
  `uo[7]` and the reserved pins unconnected. The analogue pins aren't used.
* **Grounds to leave open:** the demo board uses pins 2, 4, 12, 20, 28, 30, 34 and 36 of the 60-pin connector as analogue
  pins, but the Sky130 breakout grounds them. Leave them unconnected, so that a breakout that uses them is safe too.

## Testing without the chip

The board will be built and tested before the chip is submitted, with the CPU's Verilog running in the Tang Nano. The
FPGA then drives the bus and the strobes that the chip would drive, on the same pins, and uses the board's own address
counters, RAM and ROM. The breakout must not be fitted at the same time.

This tests everything except the chip's connection and its own delays. The FPGA responds faster than the chip will, so a
top speed that works this way isn't proven for the chip.

## Expansion header

The header carries D0–D7, A0–A15, `CLK`, reset, `MEM_OE_n`, `RAM_WE_n`, `IRQ_n`, 3.3 V, 5 V and several
grounds. All signals are 3.3 V.

* Cards have the 6 KB at `$8000`–`$97FF`. A card decodes its own part and drives the data bus only for reads there.
* *Proposed:* three slots of 2 KB, at `$8000`, `$8800` and `$9000`, with one for each card.
* `IRQ_n` is shared, with one 3.3 kΩ pull-up on the board. Every device, including the FPGA, only pulls it low or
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
* **DISP:** pull up to 3.3 V with 10 kΩ. Leave the touch pins unconnected.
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
* **Panel connector:** before power-up, check that the pin 1 marks are at the same end, and the continuity of the
  grounds.
* **First chip test:** design 0 on Tiny Tapeout's GF0p2 chip is a ROM that identifies the chip. If this run has one,
  read it with a Pico before trying the CPU.

## References

* [Tiny Tapeout design selection guide](https://tinytapeout.com/guides/get-started-had-gf0p2/#multiplexer-crash-course),
  with a signal diagram. It is for the GF0p2 chip, so don't copy its power advice.
* [Tiny Tapeout PCB files](https://github.com/TinyTapeout/pcb-files)
* [Tiny Tapeout GPIO specifications](https://tinytapeout.com/specs/gpio/)
