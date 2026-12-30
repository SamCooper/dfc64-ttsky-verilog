S6502C needs three things around it, all running from the same clock as the chip:

* **An address register.** 16 bits, loaded from `uio[7:0]` a byte at a time, that can also increment and
  clear its high byte. It must act on the strobes at the rising edge of `clk` as listed under *The
  multiplexed bus*, and hold its value when none is asserted. When `ADDR_INC` and `ZP_CLR_n` are
  asserted together, the clear must win over the carry into the high byte. The CPU never asserts any
  other pair of address strobes together, apart from `LOAD_L_n` with `ZP_CLR_n`.
* **Memory.** RAM at the bottom of memory (zero page and stack), ROM at the top (vectors). The address
  comes from the address register, the data pins go to `uio[7:0]`, and `MEM_OE_n` and `MEM_WE_n` are
  the output and write enables. `MEM_WE_n` can glitch just after the rising edge of `clk`, so combine it
  with the clock (`MEM_WE_n` OR `clk`) to write only in the second half of the cycle.
* **An address decoder.** It selects RAM, ROM or I/O from the upper address bits. The map is up to the
  board; the reference memory map is one example.

The parts must run from the same supply voltage as the Tiny Tapeout I/O.

**Example: the support board.** Any logic that behaves as above will do. The planned support board uses
standard 74LVC parts:

* **Address register: 4× 74LVC163 counters**, two for A7–A0 and two for A15–A8, with their data inputs on
  `uio[7:0]`. `LOAD_L_n` and `LOAD_H_n` drive `PE_n` of the low and high pair, `ADDR_INC` drives `CEP`
  of all four, and `ZP_CLR_n` drives `SR_n` of the high pair (`SR_n` of the low pair is tied high).
  `CET` of the lowest chip is tied high and each chip's `TC` feeds `CET` of the next, so an increment
  carries across all 16 bits.
* **Address decoder: one 74LVC00** quad NAND gate, which selects ROM for `$C000`–`$FFFF` and makes the
  RAM's upper address pins from A14 and the bank number. The RAM is enabled by A15 being low, for `$0000`–`$7FFF`. The
  I/O and video board and the expansion cards decode the space between them.
* **Bank register: one more 74LVC163**, used without counting. It holds the number of the RAM bank at `$4000`–`$7FFF`.
* **Write gate: one 74LVC1G32** OR gate, which makes the RAM's write enable from `MEM_WE_n` and `clk`.
