DFC64 needs a small support board, all clocked from the same oscillator as the chip:

* **Address counters, 4× 74HC163.** Two hold A7–A0 and two hold A15–A8. Their data inputs connect
  to `uio[7:0]`. `LOAD_L_n` and `LOAD_H_n` drive `PE_n` of the low and high pair, `ADDR_INC` drives
  `CEP` of all four, and `ZP_CLR_n` drives `SR_n` of the high pair (`SR_n` of the low pair is tied high).
  `CET` of the lowest chip is tied high and each chip's `TC` feeds `CET` of the next, so an increment
  carries across all 16 bits.
* **Memory.** RAM at the bottom of memory (zero page and stack), ROM at the top (vectors). The address
  pins come from the counters, the data pins go to `uio[7:0]`, and `MEM_OE_n`/`MEM_WE_n` drive
  `OE_n`/`WE_n` directly.
* **Address decoder.** A 74HC138 on A15–A13 splits memory into 8 KB blocks, with a 74HC08 to merge
  blocks into larger chip selects. The reference memory map below is one way to allocate them.

The parts must run from the same supply voltage as the Tiny Tapeout I/O.
