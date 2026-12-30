# I/O and video board: registers

The registers, drawing commands and video memory layouts of the
[I/O and video board](io-video-board.md). This is a draft for review: it is a paper design, nothing has been
built, and addresses can change until the CPU chip goes to fabrication.

## Overview
| Address | Size | Use |
|---|---|---|
| $8000-$97FF | 6 KB | Expansion cards. This FPGA never answers here |
| $9800-$98FF | 256 bytes | Control registers |
| $9900-$99FF | 256 bytes | Palettes |
| $9A00-$9AFF | 256 bytes | Sprite table |
| $9B00-$9BFF | 256 bytes | Flash buffer |
| $9C00-$9FFF | 1 KB | Free for this card |
| $A000-$BFFF | 8 KB | Video window |

## General rules
- R = read, W = write, RW = both. Unused bits read as 0 and should be written as 0.
- **Reads never change anything, except SER_RX ($9822).** The keyboard queue moves on only when KEY_NEXT is written.
- Multi-byte values are low byte first. Write low, then high: the pair takes effect when
  the high byte is written. This doesn't apply to the sprite table.
- The S6502C makes no extra reads or writes (checked in the microcode), unlike an original
  6502. Software meant to run on both should still avoid INC, DEC and shifts on registers
  where a write causes an action.
- An interrupt routine that uses the maths, flash or drawing registers must not interrupt
  other code using them. The simplest rule is to use each from one place only.

## System: $9800
| Address | Name | | Function | Reset |
|---|---|---|---|---|
| $9800-$9802 | CHIP_ID | R | Chip number 420405, as $42 $04 $05. Identifies the card | $42 $04 $05 |
| $9803 | VERSION | R | FPGA design version | - |
| $9804 | IRQ_FLAGS | RW | Pending events. Write 1 to a bit to clear it | $00 |
| $9805 | IRQ_ENABLE | RW | Which events interrupt the CPU | $00 |
| $9806 | CPU_SPEED | RW | Bits 0-2: speed setting, see below | $00 |
| $9807 | SOFT_RESET | W | Write $A5 to reset the CPU | - |
| $9808 | TIMER | RW | Repeating timer, 1-255 ms. 0 = off | $00 |
| $9809 | FRAME | R | Counts up once per frame, wraps at 255 | $00 |
| $980A | BANK | RW | Bits 0-2: RAM bank at $4000-$7FFF, see below | $00 |

IRQ_FLAGS and IRQ_ENABLE bits:

| Bit | Event |
|---|---|
| 0 | Vertical blank |
| 1 | Raster line reached |
| 2 | Keyboard byte arrived |
| 3 | USB serial byte arrived |
| 4 | Drawing SIGNAL command reached |
| 5 | Flash operation finished |
| 6 | Timer |
| 7 | IRQ_FLAGS only, read only: an enabled event is pending |

CPU_SPEED values. Each is the 33.75 MHz pixel clock, divided:

| Value | Divide by | CPU clock |
|---|---|---|
| 0 | 32 | 1.05 MHz |
| 1 | 16 | 2.11 MHz |
| 2 | 8 | 4.22 MHz |
| 3 | 4 | 8.44 MHz |
| 4-7 | | Unused |

Whether 3 is usable depends on the [read timing](../docs/support-board.md#read-timing) of the real board.

BANK chooses which 16 KB of RAM the CPU sees at $4000-$7FFF:
- Banks 1-7 are 112 KB of separate RAM. Bank 0 shows the fixed RAM at $0000-$3FFF a second time. The ROM should
  select bank 1 early in start-up, which then looks like ordinary 32 KB RAM.
- A new bank is in place from the clock after the write.
- Code can't switch out the bank it is running from. Keep bank switching code, and interrupt handlers, in ROM or
  the fixed RAM.
- An interrupt handler that changes BANK must read it first and put it back.
- The register itself is a [chip on the support board](../docs/support-board.md#banked-ram). The FPGA tells it when to
  load, and keeps a copy for reads. A CPU reset sets both to 0.

Single-stepping isn't a register, because a stopped CPU couldn't restart itself. Use a
Tang Nano button or USB serial commands handled by the FPGA.

## Keyboard: $9810
| Address | Name | | Function | Reset |
|---|---|---|---|---|
| $9810 | KEY_DATA | R | Oldest byte in the queue | - |
| $9811 | KEY_STATUS | RW | See below. Any write clears the error bits | $00 |
| $9812 | KEY_NEXT | W | Any write drops the oldest byte | - |
| $9813 | KEY_SEND | W | Sends a byte to the keyboard, for its LEDs | - |

KEY_STATUS: bit 7 byte available, bit 6 queue overflowed, bit 5 receive error, bit 0 busy
sending.

KEY_DATA gives raw PS/2 scan codes. The ROM turns them into characters, which saves FPGA
logic and lets software choose the layout, such as UK or US.

## USB serial: $9820
| Address | Name | | Function | Reset |
|---|---|---|---|---|
| $9820 | SER_TX | W | Sends a byte | - |
| $9821 | SER_BUSY | R | Bit 7 set while still sending. $00 when ready | $00 |
| $9822 | SER_RX | R | Received byte. **Reading it frees the receive buffer** | - |
| $9823 | SER_READY | R | Bit 7 set when a byte is waiting. $00 when there is nothing | $00 |

These are the same as the UART registers in the [test image](README.md#memory-map), so its programs run unchanged.

- Check SER_BUSY before writing SER_TX. A byte written while still sending is lost.
- Check SER_READY before reading SER_RX, and read SER_RX only once per byte.
- Two received bytes can be held. If a third arrives before SER_RX is read, it replaces the second. Nothing reports
  the loss.
- Speed is fixed at 115,200 baud. That leaves about 730 CPU clocks per byte at 8.44 MHz, but only about 90
  at the reset speed of 1.05 MHz. Raise CPU_SPEED before receiving a lot of data, or have the sender leave gaps.

## Display: $9830
| Address | Name | | Function | Reset |
|---|---|---|---|---|
| $9830 | MODE | RW | Display mode, see below | $80 |
| $9831 | PAGE | R | Bit 0: page being shown. Bit 7: swap pending | $00 |
| $9832 | SWAP | W | Any write requests a swap at the next vertical blank | - |
| $9833 | WINDOW | RW | What the CPU sees at $A000, see below | $80 |
| $9834 | BORDER | RW | Border colour, palette entry 0-127 | $00 |
| $9835 | COLOUR_BASE | RW | Palette entry used as colour 0 in text and bitmap modes | $00 |
| $9836 | SCROLL_X_LO | RW | Tile mode: horizontal scroll, 0-511 | $00 |
| $9837 | SCROLL_X_HI | RW | Bit 0 is the top bit | $00 |
| $9838 | SCROLL_Y | RW | Tile mode: vertical scroll, 0-255 | $00 |
| $9839 | CURSOR_COL | RW | Text cursor column | $00 |
| $983A | CURSOR_ROW | RW | Text cursor row | $00 |
| $983B | CURSOR_CTRL | RW | Bit 7 on, bit 6 blink, bit 0: 0 = block, 1 = underline | $00 |
| $983C | RASTER | R | Line being shown, 0-239. 255 during vertical blank | - |
| $983D | RASTER_IRQ | RW | Line that sets the raster event, 0-239 | $00 |

MODE bits 0-2:

| Value | Mode |
|---|---|
| 0 | 40x25 text (start-up) |
| 1 | 100x30 text |
| 2 | 320x200, 4 colours |
| 3 | 400x240, 2 colours |
| 4 | 160x200, 16 colours |
| 5 | 400x240 tiles |

MODE bit 6 turns sprites on (modes 2-5). Bit 7 turns the display on.

WINDOW:
- Bits 0-1: 0 = lower 8 KB of the page, 1 = upper 8 KB, 2 = font, 3 = reserved.
- Bit 7: 0 = hidden page, 1 = visible page. It follows the role, not a fixed page, so it
  stays correct after a swap.
- The font fills the first 4 KB of the window: 256 characters of 16 bytes.

Notes:
- RASTER counts pairs of panel lines over the full height, including any border. In the
  200-line modes the picture is lines 20-219.
- Scroll changes apply from the next line, so they can be used for split screens.
- COLOUR_BASE must be a multiple of 2, 4 or 16 to match the mode's colours.
- Further swap requests are ignored while one is pending.

## Drawing engine: $9840
| Address | Name | | Function | Reset |
|---|---|---|---|---|
| $9840 | DRAW_STATUS | R | See below | $40 |
| $9841 | DRAW_FREE | R | Free space in the queue, in units of 16 bytes | $7F |
| $9842 | DRAW_CTRL | W | 1 = stop and empty the queue, 2 = clear the error bit | - |
| $9843 | DRAW_DATA | W | Adds one byte to the command queue | - |

DRAW_STATUS: bit 7 drawing, bit 6 queue empty, bit 5 error (queue overflow or unknown
command). Drawing is finished when bit 7 is 0 and bit 6 is 1.

The command queue is 2 KB, fed through the single address `DRAW_DATA`.

### Commands
Each is a command byte then its values. Coordinates are signed 16-bit, low byte first, so
shapes may run off the screen. A command starts once all its bytes have arrived.

| Code | Command | Values | Bytes in total |
|---|---|---|---|
| $00 | NOP | | 1 |
| $01 | TARGET | 0 hidden page, 1 visible page | 2 |
| $02 | INK | Colour | 2 |
| $03 | DRAW_OP | 0 set, 1 XOR, 2 clear | 2 |
| $04 | SHADE | Second colour, level 0-16 | 3 |
| $05 | CLIP | Left, top, right, bottom | 9 |
| $10 | MOVE | X, Y | 5 |
| $11 | LINE_TO | X, Y | 5 |
| $12 | POLYLINE | Count, then that many X, Y points | 2 + 4 per point |
| $13 | PLOT | X, Y | 5 |
| $14 | RECT | X, Y, width, height. Filled | 9 |
| $15 | POLYGON | Count, then that many X, Y points. Filled, convex only | 2 + 4 per point |
| $20 | CLEAR | Colour. Fills the whole page | 2 |
| $21 | COPY_PAGE | Copies the visible page to the hidden page | 1 |
| $22 | COPY_RECT | Source page, flags, source X, Y, target X, Y, width, height | 15 |
| $23 | MOVE_MEM | Source, target, length, within the target page | 7 |
| $24 | FILL_MEM | Target, length, value | 6 |
| $30 | SWAP | Requests a swap and waits for it | 1 |
| $31 | WAIT_BLANK | Waits for the next vertical blank | 1 |
| $32 | SIGNAL | Sets IRQ_FLAGS bit 4 | 1 |

Notes:
- LINE_TO and POLYLINE start from the last point and leave it at their end, so linked
  lines cost 4 bytes each. The queue holds roughly 500.
- SHADE affects RECT and POLYGON. It mixes INK with a second colour in a 4x4 pattern:
  0 is all INK and 16 is all second colour.
- POLYGON covers triangles (count 3) and suits a ship's faces. The FPGA breaks it into
  triangles.
- COPY_RECT source page: 0 hidden, 1 visible. Flags bit 0: skip colour 0. Later stage.
- MOVE_MEM and FILL_MEM use byte offsets 0-$3FFF and work in every mode. MOVE_MEM copies
  from the lowest address up, which is right for scrolling text upwards.
- Codes $10-$15 and COPY_RECT work in the bitmap modes only (2-4). CLEAR and COPY_PAGE
  work in every mode. In the text and tile modes, CLEAR writes its value to every byte.
- CLEAR in the bitmap modes, and drawing in general, leaves the sprite images alone. In
  the tile mode CLEAR and COPY_PAGE affect the whole page, images included.
- TARGET, INK, DRAW_OP, SHADE and CLIP stay set until changed. DRAW_CTRL 1 returns them to
  hidden page, colour 1, set, plain ink and the whole screen.

Example frame, as a list of commands: CLEAR, then for each visible face INK, SHADE and
POLYGON, then SWAP and SIGNAL.

### Later-stage commands (codes reserved)
Built only after the commands above work and the real logic count is known. The planned
order is face skipping, 3D points, circles, dashed lines. Software should check VERSION
before using them.

| Code | Command | Values | Bytes in total |
|---|---|---|---|
| $06 | CULL | 0 off, 1 skip faces turned away from the viewer | 2 |
| $07 | DASH | 8-bit line pattern, $FF = solid | 2 |
| $16 | CIRCLE | Centre X, Y, radius. Outline | 7 |
| $17 | DISC | Centre X, Y, radius. Filled | 7 |
| $40 | MATRIX | 9 rotation values, row by row | 19 |
| $41 | POSITION | X, Y, Z of the object, relative to the viewer | 7 |
| $42 | VIEW | Screen centre X, Y, and scale | 7 |
| $43 | POINTS | First point number, count, then X, Y, Z for each | 3 + 6 per point |
| $44 | POLY_POINTS | Count, then that many point numbers. Filled, convex only | 2 + 1 per point |
| $45 | LINE_POINTS | Count, then that many point numbers, joined in order | 2 + 1 per point |

- CULL affects POLYGON and POLY_POINTS. List each face's points clockwise as seen from
  outside the object. A face whose points run anticlockwise on screen is skipped.
- DASH affects LINE_TO, POLYLINE and LINE_POINTS. SHADE also affects DISC and POLY_POINTS.
- All values are signed 16-bit, except counts and point numbers, which are bytes. MATRIX
  values are fractions, with $4000 meaning 1.0.
- POINTS turns each point by MATRIX, adds POSITION, then works out its place on screen:
  centre X + X x scale / Z, and centre Y - Y x scale / Z. Z increases away from the viewer.
- The card keeps the screen positions of 64 points, numbered 0-63.
- A face or line using a point at or behind the viewer (Z of 0 or less) is skipped whole.
- All the drawing commands here work in the bitmap modes only.
- DRAW_CTRL 1 also sets CULL to off and DASH to solid.

Example ship: MATRIX, POSITION and POINTS, then for each face INK, SHADE and POLY_POINTS.
CULL and VIEW are set once at the start.

## Maths: $9850
| Address | Name | | Function |
|---|---|---|---|
| $9850-$9851 | MATH_A | RW | First number, signed 16-bit |
| $9852-$9853 | MATH_B | RW | Second number, signed 16-bit |
| $9854-$9857 | PRODUCT | R | A x B, signed 32-bit |
| $9858-$9859 | MATH_C | RW | Divisor, signed 16-bit. Writing the high byte starts the divide |
| $985A-$985B | QUOTIENT | R | (A x B) / C, signed 16-bit |
| $985C | MATH_STATUS | R | Bit 7 divide busy, bit 6 result too big or divide by zero |

- The product should be ready by the CPU's next instruction.
- The divider is there because perspective needs a divide for every point, which is slow
  on a 6502. It does "position x scale / distance" in one step. Estimated at
  150-250 logic units and about 1 microsecond.

## Flash disk: $9860
| Address | Name | | Function | Reset |
|---|---|---|---|---|
| $9860-$9862 | FLASH_ADDR | RW | Address in the 4 MB flash | $000000 |
| $9863 | FLASH_CMD | W | Starts a command, see below | - |
| $9864 | FLASH_STATUS | R | Bit 7 busy, bit 6 last command failed, bit 5 unlocked | $00 |
| $9865 | FLASH_UNLOCK | W | Write $A5 to allow one write or erase | - |
| $9866 | FLASH_COUNT | RW | Command 4: number of 256-byte blocks, 1-64 | $01 |
| $9867 | FLASH_DEST | RW | Command 4: first 256-byte block in the page, 0-63 | $00 |

| FLASH_CMD | Action |
|---|---|
| 1 | Read 256 bytes into the buffer at $9B00 |
| 2 | Write the 256-byte buffer to flash. The area must be erased first |
| 3 | Erase the 4 KB block containing the address |
| 4 | Read straight into the hidden page, for pictures |

- Commands 1, 2 and 4 ignore the low byte of the address, and move the address on past the
  data when they finish. Command 3 leaves it alone.
- Don't use the buffer while the busy bit is set. A command given while it is set is ignored.
- An unknown command sets bit 6 of FLASH_STATUS. The next good command clears it.
- The first version, for the [test image](disk-and-menu.md#flash-reader), has only command 1 and no FLASH_COUNT,
  FLASH_DEST or unlock. Its buffer is read only.
- The unlock step guards against a runaway program wiping the disk.
- The FPGA can't write to the CPU's RAM, so programs are copied from the buffer by the CPU.

## Performance counter: $9870
| Address | Name | | Function | Reset |
|---|---|---|---|---|
| $9870 | PERF_CTRL | RW | See below | $00 |
| $9874-$9877 | PERF_COUNT | R | The count, unsigned 32-bit | $00000000 |

PERF_CTRL bits:

| Bit | Use |
|---|---|
| 0 | 1 = count, 0 = stop and hold the count |
| 1 | What to count: 0 = CPU clocks, 1 = microseconds |
| 2 | Write 1 to clear the count and the overflow bit. Reads as 0 |
| 7 | Read only: the count has overflowed and wrapped to 0 |

| Action | CPU clocks | Microseconds |
|---|---|---|
| Clear and start | $05 | $07 |
| Stop | $00 | $02 |
| Carry on from the held count | $01 | $03 |

- CPU clocks measure how efficient the code is, whatever the clock speed. Microseconds measure real time, so they
  also show the effect of CPU_SPEED.
- Stop the count before reading it, as the four bytes could otherwise come from different moments. Clear it when
  changing what it counts.
- Stopping and carrying on leaves work such as printing out of a measurement.
- The instructions that start and stop the count add a small fixed amount. Time an empty section once and subtract it.
- It overflows after about 9 minutes of CPU clocks at 8 MHz, or 71 minutes of microseconds.

$9878-$98FF is spare. So are the unlisted addresses in each group.

## Palettes: $9900
- 128 entries of 2 bytes: 8 palettes of 16 colours.
- Each entry is RGB565, low byte first: bits 0-4 blue, 5-10 green, 11-15 red.
- The FPGA loads default colours at power-up, so text is readable at once.

## Sprite table: $9A00
32 sprites of 8 bytes. Sprite 0 is in front.

| Byte | Use |
|---|---|
| 0 | X, low byte |
| 1 | X, high byte. Signed, so sprites can enter from the left |
| 2 | Y. 0-239, with 240-255 meaning -16 to -1 |
| 3 | Image number, 0-31 |
| 4 | Bits 0-2 palette, 3 flip left-right, 4 flip up-down, 5 behind the picture, 7 on |
| 5-7 | Reserved |

- Colour 0 is transparent. Each sprite pixel is 2x2 panel pixels in every mode.
- X and Y are measured from the top left of the picture. In 160x200 mode, X still runs
  0-319.
- Update the table during vertical blank to avoid tearing.

## Video memory layouts
Offsets are within a 16 KB page. The window shows $0000-$1FFF as bank 0 and $2000-$3FFF
as bank 1.

| Mode | Layout |
|---|---|
| 40x25 text | Characters $0000 (1,000 bytes), colours $1000 (1,000) |
| 100x30 text | Characters $0000 (3,000), colours $1000 (3,000) |
| 320x200, 4 colours | 80 bytes per line, 4 pixels per byte, $0000-$3E7F |
| 400x240, 2 colours | 50 bytes per line, 8 pixels per byte, $0000-$2EDF |
| 160x200, 16 colours | 80 bytes per line, 2 pixels per byte, $0000-$3E7F |
| Tiles | Map $0000 (2 KB), attributes $0800 (2 KB), tiles $1000 (8 KB) |

- Text colour byte: bits 0-3 text, bits 4-7 background.
- Bitmaps run left to right, top to bottom. The leftmost pixel is in the highest bits.
- Tile map: 64 per row, 32 rows. Attribute bits 0-2 palette, 3 flip left-right, 4 flip
  up-down, 5 in front of sprites.
- Tiles and sprite images: 16 colours, 2 pixels per byte. A tile is 32 bytes and a sprite
  image 128.
- Sprite images are at $3000-$3FFF in every mode. With page swapping, both pages need a
  copy.

**Sprite limit:** the 320x200 and 160x200 pictures use all but 384
bytes of a page, which overlaps most of the sprite images. Only images 29, 30 and 31 are
free in those modes. The tile and 400x240 modes have all 32.

## To decide
- `SOFT_RESET`: whether it also resets the card. Suggested: reset the registers and empty the drawing queue,
  but keep video memory.
- `MODE`: when a change takes effect. Suggested: at the next vertical blank.
- `FLASH_DEST` and `FLASH_COUNT`: what happens when together they run past the end of the page. Suggested: the
  command fails and sets bit 6 of `FLASH_STATUS`.
