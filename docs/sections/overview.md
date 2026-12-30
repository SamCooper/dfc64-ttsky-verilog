![S6502C logo](../logo.svg "S6502C")

S6502C is an 8-bit CPU that runs the NMOS 6502 instruction set, built as an ASIC for
[Tiny Tapeout](https://tinytapeout.com) on the SkyWater Sky130 process. It is hand-written
Verilog, verified with a cocotb test suite that runs real 6502 programs.

A 6502 needs a 16-bit address bus and an 8-bit data bus, 24 signals in all. A Tiny Tapeout tile
has 8 inputs, 8 outputs and 8 bidirectional pins, so S6502C time-multiplexes both buses onto the
8 bidirectional pins and the address is held off-chip in an external address register. To save clocks,
one dedicated signal steps that register to the next address (so code and operands are read without
sending the address again) and another clears its high byte (so a zero-page address takes one transfer
instead of two).

**At a glance**

* All 151 official NMOS 6502 opcodes in all 13 addressing modes, with the NMOS
  `JMP ($xxFF)` page-wrap bug fixed: the pointer's high byte is read from the next page.
* `IRQ_n` (level-sensitive, masked by I) and `NMI_n` (edge-triggered) inputs, plus `BRK`/`RTI`, with
  the standard vectors at `$FFFA`–`$FFFF`.
* 64 KB address space over a multiplexed bus: low address, high address, then data on `uio[7:0]`.
* Microcoded control unit: 4 to 19 clocks per instruction (see
  [opcode coverage](../opcode-coverage.md) for each opcode's count).
* Not cycle-compatible with a 6502: programs run correctly, but timing loops must be re-tuned.

**Not supported:** decimal (BCD) mode. `SED` and `CLD` set and clear the D flag, and `PHP`/`PLP`/`BRK`/`RTI`
save and restore it, but `ADC` and `SBC` ignore it and always do binary arithmetic. The undocumented
("illegal") 6502 opcodes aren't implemented, and what they do is undefined.
