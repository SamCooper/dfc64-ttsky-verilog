1. Build the support board described under *External hardware*, or use any memory system that
   follows the bus protocol above.
2. Put a 6502 program in ROM, with the reset vector at `$FFFC/D` pointing to it. Code assembled for a
   real 6502 runs unchanged, unless it uses decimal mode or depends on instruction timing.
3. Hold `IRQ_n` and `NMI_n` (`ui[0]`, `ui[1]`) high if the program doesn't use interrupts.
4. Start the clock, pull `rst_n` low for a few clocks, then release it. The CPU reads the reset vector
   and starts running.
5. Check the results your program writes to RAM or I/O, or watch `uo[5:0]` and `uio[7:0]` with a
   logic analyser. Each instruction starts with `LOAD_L_n` then `LOAD_H_n` followed by a read: the
   two bytes loaded are the PC, and the byte read is the opcode.

The stack pointer isn't set by reset, so start the program with `LDX #$FF` / `TXS`.
