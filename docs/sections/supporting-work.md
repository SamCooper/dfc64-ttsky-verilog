These support the ASIC; they aren't part of the Tiny Tapeout submission.

* **[FPGA board](../../fpga/README.md).** A Tang Nano 9K with two roles. Now, a test image runs the
  unmodified CPU Verilog with the address register, RAM, ROM and a UART modelled around it, so it
  replaces the chip and the support board. It runs the Woz Monitor over a serial terminal, which shows
  the CPU working on real hardware before fabrication. Later, once the support board exists, it becomes the board's I/O and video: a PS/2
  keyboard interface and a memory-mapped video interface driving a 5-inch colour LCD.
* **[Support board](../support-board.md).** The planned PCB that will carry the chip, with the
  address register and decoder built from 74HC parts, plus RAM, ROM and I/O. The design files will be
  added here when ready.
* **[Development notes](../development.md).** How the design is written and tested, how the control
  unit is generated, and how this documentation is built.
