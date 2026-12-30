### Reference memory map

The CPU itself fixes only what any 6502 does: zero page at `$0000`–`$00FF`, the stack at
`$0100`–`$01FF`, and the vectors at `$FFFA`–`$FFFF`. Everything else is set by the external
address decoder. The planned support board uses this map:

| Address range | Size | Use |
| :--- | :--- | :--- |
| `$0000`–`$3FFF` | 16 KB | Fixed RAM, including zero page and stack |
| `$4000`–`$7FFF` | 16 KB | Banked RAM: one of seven banks, 112 KB in total |
| `$8000`–`$97FF` | 6 KB | Expansion cards |
| `$9800`–`$9FFF` | 2 KB | I/O registers |
| `$A000`–`$BFFF` | 8 KB | Window into video memory |
| `$C000`–`$FFFF` | 16 KB | ROM, including the vectors |

On the planned board, the I/O registers and the video window are provided by the Tang Nano 9K FPGA board
(keyboard, screen, serial port and flash disk). The simulation tests use a simpler map, with RAM up to
`$BFFF` and ROM from `$C000`. The FPGA test image, which stands in for the whole board, uses a map of its own.
