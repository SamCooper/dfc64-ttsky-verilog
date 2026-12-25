### Reference memory map

The CPU itself fixes only what any 6502 does: zero page at `$0000`–`$00FF`, the stack at
`$0100`–`$01FF`, and the vectors at `$FFFA`–`$FFFF`. Everything else is set by the board's address
decoder. The planned support board divides memory with a 74HC138 on A15–A13:

| Address range | Size | Decoder outputs | Use |
| :--- | :--- | :--- | :--- |
| `$0000`–`$5FFF` | 24 KB | `Y0`–`Y2` | System RAM, including zero page and stack |
| `$6000`–`$7FFF` | 8 KB | `Y3` | Memory-mapped I/O |
| `$8000`–`$BFFF` | 16 KB | `Y4`–`Y5` | Video RAM (framebuffer) |
| `$C000`–`$FFFF` | 16 KB | `Y6`–`Y7` | ROM, including the vectors |

On the planned board, the I/O and video RAM blocks are provided by the Tang Nano 9K FPGA board (PS/2
keyboard and LCD video). The simulation tests use only RAM up to `$BFFF` and ROM from `$C000`. The
FPGA test image, which stands in for the whole board, uses a simpler map of its own.
