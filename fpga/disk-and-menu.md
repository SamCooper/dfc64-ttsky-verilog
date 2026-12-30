# Flash disk and program menu

An interim system for the [test image](README.md#test-image): a ROM that lists the programs in the Tang Nano's 4 MB
flash chip, and loads and runs the one you choose. Changing a program then means rewriting the disk, not rebuilding the
FPGA image. It all works on the real board, with the programs in
`programs/disk/`.

The registers and disk format are meant to carry over to the [I/O and video board](io-video-board.md) and its DOS. This
first version only reads the disk. A PC writes it.

| Part | Where it is |
|:--|:--|
| Flash reader | `src/reg_flash.v` |
| Flash reader tests | `test/flash/`, run with `test/run_flash.sh` |
| Menu ROM | `programs/menu.asm`, tested by `test/menu/` and `test/run_disk.sh` |
| ROM call addresses, for programs to include | `programs/coop128.inc` |
| Disk builder | `build/make_disk.py`, tested by `test/disk/` |
| Upload and backup scripts | `build/upload_disk.sh`, `build/backup_flash.sh` |
| Programs on the disk | `programs/disk/`, listed in `programs/disk.txt` |

## Flash reader

`reg_flash.v` has the registers at `$9860`–`$9864` and the 256-byte buffer at `$9B00`, as in the
[register reference](registers.md#flash-disk-9860), but only command 1 (read). Every other command fails, so nothing the
CPU does can change the disk.

| Port | Direction | Use |
|:--|:--|:--|
| `sys_clk` | in | 27 MHz board clock, for the flash signals |
| `clk`, `rst_n`, `mem_read_n`, `mem_write_n`, `address`, `value_in` | in | CPU bus, as for `reg_timer.v` |
| `value_out` | out | `$00` unless one of its own addresses is being read, so it can be ORed with the others |
| `flash_clk`, `flash_cs_n`, `flash_mosi` | out | To the flash chip |
| `flash_miso` | in | From the flash chip |

What it has to do:

* **Read command.** Send `$03` and the 24-bit address, highest bit first, then read 256 bytes. The low byte of the
  address is sent as `$00`. The faster read command `$0B`, with its extra dummy byte, is also accepted by the tests.
* **SPI mode 0 or 3.** Change `flash_mosi` on the falling edge of `flash_clk`. Both sides sample on the rising edge.
  Keep `flash_cs_n` high for at least 100 ns between commands.
* **Speed.** A read takes no more than 1 ms, so `flash_clk` must run at 2.1 MHz or more. Half of `sys_clk`, 13.5 MHz,
  takes about 0.15 ms.
* **Busy.** Bit 7 of `FLASH_STATUS` is set by the third CPU clock after the write to `FLASH_CMD`, and stays set until the
  whole buffer is ready.
* **Two clocks.** The CPU's writes are in the `clk` domain and the flash signals in `sys_clk`, so what passes between
  them needs synchronising. The tests run with the CPU clock at `sys_clk` divided by 26, as now, and by 4.
* **Buffer.** It is made from distributed RAM, because block RAM is scarce: RAM and ROM use 24 of the 26 blocks. Yosys only
  does this if the write is alone in an `always @(posedge sys_clk)` block with no reset, and the read is unclocked. The
  synthesis report should show 32 `RAM16SDP4` cells. If it shows about 2,000 extra flip-flops instead, the write is mixed
  in with other logic.

The pins are in the [board design](io-video-board.md#pins). The [disk label test](README.md#disk-label-test) passed on the
real board on 30 December 2026, which proves them.

## Memory rules for programs

| Address | Use |
|:--|:--|
| `$0000`–`$00EF` | Free for the program |
| `$00F0`–`$00FF` | Used by the ROM calls |
| `$0100`–`$01FF` | Stack |
| `$0200`–`$03EF` | Free for the program's data, but programs can't be loaded here |
| `$03F0`–`$03FF` | Interrupt addresses, and reserved for the ROM |
| `$0400`–`$7FFF` | Programs and their data: 31 KB |

On the support board, `$4000`–`$7FFF` is [banked](../docs/support-board.md#banked-ram). The ROM selects bank 1 at start-up,
and again each time the menu starts, so a program always loads into bank 1. A program may switch banks for its own data,
but its code there, its interrupt handlers and any text it gives to `PUTS` must be in memory that is still showing. The
test image has no banks, and ignores the `BANK` register.

The menu uses the free areas itself, but keeps nothing there while a program runs. A program can't rely on what RAM
holds when it starts, apart from its own file.

A program starts with interrupts disabled, decimal mode off, and a stack that is empty except for a return address. It
can go back to the menu with `RTS` (with the stack as it was at the start), by jumping to `EXIT`, or with `BRK`. The
board's reset button always returns to the menu.

## ROM calls

Each is a `JMP` at a fixed address, so programs keep working when the ROM changes. Programs that use these for text will
also work when the screen and keyboard replace the serial port.

| Address | Name | Does | Changes |
|:--|:--|:--|:--|
| `$FF00` | `EXIT` | Returns to the menu. Use `JMP` | |
| `$FF03` | `PUTC` | Sends the character in A | Flags |
| `$FF06` | `GETC` | Waits for a character and returns it in A. Doesn't echo it | A, flags |
| `$FF09` | `CHECK` | Sets carry if a character is waiting, clears it if not | Flags |
| `$FF0C` | `PUTS` | Sends the text at the address in A (low) and X (high), up to a zero byte | A, X, Y, flags |

`$FF0F`–`$FF2F` is reserved for more calls. A new line is sent as 13, 10. The Enter key arrives as 13.

`programs/coop128.inc` has these names, and the interrupt addresses below. A small program looks like this:

```
        .include "coop128.inc"
        .org $0400
        lda #<text
        ldx #>text
        jsr PUTS
        rts                     ; back to the menu
text:   .byte "Hello", 13, 10, 0
```

## Interrupts

The ROM's vectors jump through two addresses in RAM. They are in the same order as the CPU's own vectors:

| Address | Holds |
|:--|:--|
| `$03FA`–`$03FB` | Address of the NMI handler |
| `$03FE`–`$03FF` | Address of the IRQ and `BRK` handler |

Before starting each program, the menu points them at handlers of its own: NMI and IRQ do nothing, and `BRK` prints the
address it was at and returns to the menu. A program must set its own IRQ handler before `CLI`, because the default one
doesn't clear the cause of the interrupt. The handler is entered with the registers as the interrupted program left
them, and ends with `RTI`.

## Disk format

The disk is the whole 4 MB flash chip, divided into 1,024 blocks of 4 KB. A block is the smallest area that can be
erased. The first block is a directory that describes every file, and the rest hold the files themselves:

| Block | Flash address | Holds |
|:--|:--|:--|
| 0 | `$000000`–`$000FFF` | The directory: the disk label, then one entry for each file |
| 1–1023 | `$001000`–`$3FFFFF` | The contents of the files, and nothing else |

* **Files** start at the beginning of a block and fill as many consecutive blocks as they need. For example, a 5,000-byte
  file takes two blocks. The rest of its last block is unused.
* **Unused bytes** are `$FF`, as in erased flash.
* **Listing the disk** only needs the directory. One 256-byte read covers 8 entries, and the menu stops at the first entry
  that has never been used, so a disk with a few programs takes one read and a full one takes 16.
* **Loading a file** goes straight to it: its directory entry gives its first block and its length.

### Directory entries

The directory is 128 entries of 32 bytes, which fills block 0. Entry 0 is the disk label, and entries 1–127 each describe
one file. This is the layout of one entry:

| Byte | Use |
|:--|:--|
| 0 | State: `$FF` never used, `$01` in use, `$00` deleted |
| 1 | Type: `$00` disk label, `$01` program, `$02` data |
| 2–17 | Name: 16 ASCII characters, padded with spaces |
| 18–19 | Load address: where in RAM the file goes |
| 20–21 | Run address: where the program starts |
| 22–24 | Length of the file in bytes |
| 25–26 | First block of the file, 1–1023 |
| 27–28 | Checksum of the file |
| 29–31 | Reserved, `$FF` |

* **Numbers** are low byte first.
* **The disk label**, entry 0, has the name `COOP128 DISK 1`, where the 1 is the format version. Its state is `$01`, its type
  is `$00`, and its bytes 18–31 are `$FF`. If it doesn't match, the menu reports that there is no disk, instead of listing
  whatever the flash holds.
* **The state values** only ever change bits from 1 to 0, so a file can be added or deleted without erasing the
  directory. Entries are used in order, so the first one with state `$FF` marks the end.
* **The checksum** is the CRC-16 of the file, of the kind called CCITT-FALSE. Start with `$FFFF`. For each byte, XOR it
  into the high byte, then eight times: shift left, and if a 1 came out of the top, XOR with `$1021`. The text `123456789`
  gives `$29B1`. A 512-byte table in the ROM replaces the eight shifts to make it quicker.
* **A program** must load at `$0400` or above, end at or below `$7FFF`, and have its run address inside the file. The disk
  builder refuses anything else, and the menu checks again before loading.

## Building and writing a disk

From `fpga/`, after `source ../env.sh`:

```sh
build/backup_flash.sh ~/flash_backup.bin   # once, before the first upload: save what is in the flash now
build/upload_disk.sh                       # build the disk and write it to the flash (uses sudo)
build/make_disk.py                         # only build it, as build/out/disk.bin
build/make_disk.py --list build/out/disk.bin
python3 -m pytest test/disk                # test the disk builder
```

`programs/disk.txt` lists what goes on the disk: one line for each program, with its name and its assembly file. Names
can't contain spaces. A program's `.org` sets where it loads, and it runs from its first byte, so it must begin with
code. It must not have the vectors at `$FFFA` that a ROM program needs.

`upload_disk.sh` rewrites the whole disk and checks it afterwards. It doesn't affect the CPU image, which `upload.sh` puts
in the FPGA's internal flash. To put a backup back, run
`sudo ~/tools/oss-cad-suite/bin/openFPGALoader -b tangnano9k --external-flash --verify ~/flash_backup.bin`.

## Menu

```
COOP128 menu
1 echo
2 hello
3 wozmon
Run which program?
```

Type a number and press Enter. The menu loads the program into RAM, works out the checksum from what RAM now holds, and
starts it. It gives an error and stays in the menu if the number isn't listed, the flash reports a failure or takes too
long, or the checksum is wrong. Data files aren't listed.

The [self-test](README.md#self-test) stays as a ROM of its own, because it uses most of the RAM.
