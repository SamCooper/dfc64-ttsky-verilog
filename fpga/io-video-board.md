# I/O and video board: design

The Tang Nano 9K as the I/O and video card of the [support board](../docs/support-board.md). The card is called the
Display And Vector Engine II, chip number 420405. The goal is a standalone computer with a keyboard, a screen and a
built-in disk, able to draw wireframe and filled 3D in the style of Elite.

It is a paper design: nothing has been built or synthesised, and all resource and speed figures are estimates.
Sections marked *proposed* aren't settled yet. The [register reference](registers.md) has the programming details.

## Overview

* **Bus:** the card watches the CPU's multiplexed bus and keeps its own copy of the address. It answers at
  `$9800`–`$9FFF` (I/O registers) and `$A000`–`$BFFF` (video window), and drives the data bus only for reads there.
  It must never answer at `$8000`–`$97FF`, which is for expansion cards.
* **Screen:** a 4.3-inch, 800×480 RGB panel. HDMI isn't used, because it shares pins 68–75 with the panel.
* **Video memory:** two 16 KB pages in true dual-port block RAM, swapped at vertical blank. The PSRAM isn't used.
* **Video window:** shows the lower or upper half of a page, or the font. A register bit chooses the hidden page,
  which suits animation, or the visible page, which suits text.
* **Font:** loaded into block RAM at power-up, and writable by the CPU through the window.
* **CPU support:** the card generates the CPU clock and reset, controls the
  [RAM bank](../docs/support-board.md#banked-ram), and [selects the design](../docs/support-board.md#clock-reset-and-design-selection) on the Tiny Tapeout chip.
* **Maths:** a 16×16 multiplier and a divider for 3D.
* **Performance counter:** counts CPU clocks or microseconds, for timing programs.
* **Keyboard:** gives raw scan codes, which the ROM translates.
* **Not included:** sound, which is left to a future expansion card, and an SD card.

## Display modes

| Mode | Colours | Bytes | On the panel |
|:--|:--|:--|:--|
| 40×25 text (at start-up) | 16 | 2,000 | 640×400 with border |
| 100×30 text, 8×16 font | 16 | 6,000 | Full screen, native resolution |
| 320×200 bitmap | 4 | 16,000 | Doubled, with border |
| 400×240 bitmap | 2 | 12,000 | Doubled, full screen |
| 160×200 bitmap | 16 | 16,000 | 4× wide, 2× high, with border |
| 400×240 tiles | 16 per tile | 16 KB | Doubled, full screen |

* **Border:** a 640×400 picture has 80 pixels at each side and 40 at top and bottom.
* **Tiles:** a 64×32 map with attributes (4 KB), 256 tiles of 8×8 (8 KB) and 32 sprite images of 16×16 (4 KB), with
  smooth scrolling.
* **Sprites:** 32 on screen, about 16 per line, over the bitmap and tile modes. In 320×200 and 160×200 only 3 sprite
  images fit in the page, against 32 elsewhere.
* **Palette:** entries are chosen from 65,536 colours (RGB565).
* **Raster interrupt:** for split screens. There are about 500 CPU clocks per doubled line at 8 MHz.
* **Text size on the panel:** 100×30 characters are about 0.9 × 1.9 mm, and 40×25 characters about 1.9 × 1.9 mm. The
  larger mode is wider but not taller, since 25 rows in 400 lines leaves 16 pixels per row.

## Drawing engine (proposed)

One engine, sharing memory access and clipping:

* Lines (Bresenham) with set, clear and XOR. Connected lines need about 4 bytes each.
* Rectangle fill, clear and copy.
* Filled triangles with dither patterns, as a second stage.
* Clipping of off-screen coordinates.
* Page swap as a queued command, so the CPU can queue "clear, draw, swap".

Estimated speed:

* 3 clocks per line pixel at about 33 MHz: roughly 180,000 pixels per 60 Hz frame, against about 1,000 for the CPU
  at 8 MHz.
* A full-page clear in about 0.5 ms and a copy in under 1 ms.
* At 20 frames per second, the CPU has 400,000 clocks per frame at 8 MHz.

### Later stage

These are agreed and have command codes reserved. They are added in this order, only once the rest is built and the
real logic count is known. Until then, the CPU draws circles as short lines.

| Addition | Logic units |
|:--|:--|
| Skip faces turned away from the viewer | 50–100 |
| 3D point transform: rotate, move and project up to 64 points | 400–700 |
| Circles, outline and filled | 150–300 |
| Dashed lines | about 50 |

## Program storage

* **Flash disk:** the Tang Nano's 32 Mbit (4 MB) SPI flash is the main program storage. The FPGA handles the flash
  signals and gives the CPU read, write and erase commands.
* **USB serial:** a loader in ROM copies programs to RAM, taking about 3 seconds for 32 KB at 115,200 baud. It stays
  in ROM for recovery.
* **Internal flash:** the FPGA also has 608 Kbit (76 KB) of user flash. No use is planned.

The computer starts at a command prompt, with a simple DOS to list and load files. The proposed DOS takes an estimated
2–4 KB of ROM:

* Commands: `DIR`, `LOAD`, `SAVE`, `RUN`, `DEL` and `RECV`. `MENU` could come later.
* A directory of 128 entries of 32 bytes, filling one 4 KB block. The first is the disk label. The format is on the
  [flash disk page](disk-and-menu.md#disk-format).
* Files in consecutive 4 KB blocks, with a tidy-up command for gaps.
* New entries use blank slots, and deleting marks an entry unused, to limit erases.

The start-up text is 38 characters, which fits the 40-column mode:

```
DISPLAY AND VECTOR ENGINE II  128K RAM
```

## FPGA resources

**Block RAM:** 21–23 of 26 blocks, or 22–24 if the flash buffer needs its own. The pages take 16, the font 2, the command
queue 1, and the rest is for sprites and line buffers. The flash buffer might fit in distributed memory instead.

| Logic | Units |
|:--|:--|
| Display modes and palettes | 900–1,300 |
| 32 sprites | 800–1,200 |
| Lines, rectangles, clear and copy | 800–1,200 |
| Filled triangles | 500–800 |
| CPU bus and registers | 400–600 |
| Keyboard, USB serial, flash | 400–600 |
| Hardware divider | 150–250 |
| **Total** | **3,950–5,950 of 8,640** |

* Treat about 6,900 units (80%) as the practical limit, and check the count after each stage.
* The later-stage drawing commands would add about 650–1,150. If every estimate came out high the total would be about
  7,100, just over the limit. The 64 stored points need about 2,100 bits of distributed memory, not block RAM.
* The performance counter would add about 80–120, which the table doesn't include.
* If space runs short, cut the number of sprites first.
* The multiplier uses the FPGA's 18×18 hardware multipliers, of which there are 20.

## Clocks

Both clocks come from the 27 MHz clock on pin 52, through one of the FPGA's two PLLs.

* **Panel pixel clock:** 27 MHz × 5 / 4 = 33.75 MHz. It is still to be confirmed that this suits the panel.
* **CPU clock:** the pixel clock divided by 32, 16, 8 or 4, giving 1.05, 2.11, 4.22 or 8.44 MHz. `CPU_SPEED` in the
  [registers](registers.md#system-9800) chooses it, and it starts at the slowest.

The CPU therefore stays in step with the video logic, so passing data between them is simpler and safer than with two
unrelated clocks. Dividing by an even number also gives the even clock that the
[RAM write enable](../docs/support-board.md#ram-write-enable) relies on. Change speed only at a point that can't produce
a short clock pulse.

## Bus timing

* **Clock buffer:** the CPU clock must go through a `BUFG`. A trial build of the video memory had 27 hold violations
  without one and none with it.
* **Writes:** captured on the rising edge of `CLK`.
* **Reads:** block RAM needs a clock edge to read, but the address settles only after the rising edge of `CLK` and the CPU
  captures the data on the next one. Reading on the falling edge is one way to do it, and leaves about 59 ns at 8.44 MHz.
* **Interrupts:** `IRQ_n` is shared with expansion cards, so only pull it low or let go.
* **RAM bank:** `LOAD_BANK_n` loads the support board's [bank register](../docs/support-board.md#banked-ram). It must be low
  while the CPU writes to `$980A`, worked out without a clock edge from the card's copy of the address and `MEM_WE_n`. The
  card keeps its own copy of the value for reads of `$980A`, and clears it when it resets the CPU.

## Pins

Panel signals (20 pins, from Sipeed's example):

| Signal | FPGA pins |
|:--|:--|
| Clock, DE, V-sync, H-sync | 35, 33, 34, 40 |
| R[0..4] | 75, 74, 73, 72, 71 |
| G[0..5] | 70, 69, 68, 57, 56, 55 |
| B[0..4] | 54, 53, 51, 42, 41 |

The other fixed pins are the 27 MHz clock (52), USB serial (17, 18), buttons (3, 4) and flash: clock 59, chip select 60,
data out 61 and data in 62. The flash pins come from the schematic text and are still to be traced to the chip.

**3.3 V pins:** 25–32, 36–39, 48, 49, 63, 76 and 77. All 17 are used:

* 16 for the CPU bus: 8 data, `LOAD_L_n`, `LOAD_H_n`, `ADDR_INC`, `ZP_CLR_n`, `MEM_WE_n`, `MEM_OE_n`, `CLK` and `IRQ_n`.
* 1 for the CPU reset.

Pin 36 is the only one of these that is clock-capable.

**1.8 V pins:** 79–86.

| Use | Pins |
|:--|:--|
| PS/2 clock and data | 2 |
| Tiny Tapeout design selection | 3 |
| `LOAD_BANK_n`, for the RAM bank register | 1 |
| Pin 86, the Tang Nano's own backlight control: keep low | 1 |
| Spare (could be a case reset button) | 1 |

* According to Sipeed's pin map, the 17 3.3 V pins and the 20 panel signals are all on the headers.
* Some also go to the SD slot and the SPI screen connector, so leave those empty.
* Pins 68–75 have HDMI pull-ups. That is fine for the panel, but use them for nothing else, and never use HDMI with
  the panel plugged in. The support board is laid out to
  [keep HDMI possible](../docs/support-board.md#keeping-hdmi-possible) with the panel unplugged.
* The panel's datasheet says HSYNC and VSYNC may be grounded if not used. If the panel runs on DE alone, that frees pins
  34 and 40. Test this on the real panel first.

## Build order (proposed)

1. Test pattern on the panel
2. Text modes and keyboard
3. USB serial loader and flash disk
4. Bitmap modes and page swap
5. Drawing engine: clear, copy and lines, then filled triangles
6. Tiles, then sprites
7. Later-stage drawing commands, if there is room

The card is developed on the support board [before the chip exists](../docs/support-board.md#testing-without-the-chip), with
the CPU running in the same FPGA. The CPU takes roughly 2,000 logic units and no block RAM, as the RAM and ROM are on the
board. The block RAM estimate therefore still fits, but the logic would come to about 5,950–7,950 units, against a
practical limit of 6,900. Tiles and sprites may have to wait until the CPU is in its own chip.

## Still to decide

* The operating system, BASIC, and the look of the prompt.
* The open points in the [register draft](registers.md#to-decide).

## References

* [RGB panel project for this board](https://github.com/flufy3d/TangNano9K), with pin and timing files (33.75 MHz pixel
  clock on a 5-inch 800×480 panel)
* [Sipeed examples](https://github.com/sipeed/TangNano-9K-example) (see `lcd_led`)
* [Tang Nano 9K pin map](https://en.wiki.sipeed.com/hardware/en/tang/Tang-Nano-9K/Nano-9K.html)
* [Tang Nano 9K schematic](https://dl.sipeed.com/fileList/TANG/Nano%209K/2_Schematic/Tang_nano_9K_3674_schematics.pdf)
